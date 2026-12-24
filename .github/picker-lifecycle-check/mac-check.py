import concurrent.futures
import importlib.machinery
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import time

ROOT, ENGINE, BASE = (os.path.realpath(path) for path in sys.argv[1:4])
WORK = os.path.join(os.environ.get("RUNNER_TEMP", "/tmp"), "mac-check")
MAC = sys.platform == "darwin"
FEATURE = os.environ.get("FEATURE", "EntertainmentUI")
loader = importlib.machinery.SourceFileLoader("lint_linux", os.path.join(ROOT, "tools/lint-linux"))
lint = importlib.util.module_from_spec(importlib.util.spec_from_loader("lint_linux", loader))
loader.exec_module(lint)


def applies(condition):
    names = (condition or {}).get("platformNames") or []
    return (not names or "macos" in names) and (condition or {}).get("config") != "release"


read = lint.dump
lint.applies, lint.HOST_VIEW, lint.HOST = applies, set(), None
skipped = {}


def dump(folder, linux, cache):
    try:
        return read(folder, False, cache)
    except RuntimeError as error:
        reason = next((line.split("error: ")[-1] for line in str(error).splitlines() if "error: " in line), str(error)[-200:])
        skipped[os.path.basename(folder)] = reason[:160]
        print("cannot read", folder, reason, flush=True)
        return None


lint.dump = dump


def tool(name):
    return subprocess.run(["xcrun", "-f", name], check=True, capture_output=True, text=True).stdout.strip() if MAC else shutil.which(name)


SWIFTC = tool("swiftc")
SDK = subprocess.run(["xcrun", "--sdk", "macosx", "--show-sdk-path"], check=True, capture_output=True, text=True).stdout.strip() if MAC else ""
TARGET = ["-target", os.uname().machine + "-apple-macos12.0", "-sdk", SDK] if MAC else []
TOLERANT = ["-Xfrontend", "-experimental-allow-module-with-compiler-errors"]


def annotate(kind, title, text):
    print(f"::{kind} title={title}::" + text[:3500].replace("%", "%25").replace("\r", "").replace("\n", "%0A"), flush=True)


def errors(text):
    found = {}
    for line in text.splitlines():
        match = re.match(r"(.*?):(\d+):\d+: (?:fatal )?error: (.*)", line)
        if match:
            found.setdefault(os.path.basename(match[1]), []).append(match[3])
    return found


def compile_swift(module, output, includes):
    files = [path for path in module.files() if path.endswith(".swift")]
    plugins = {usage["plugin"][0] for usage in module.record.get("pluginUsages") or []}
    if module.record.get("resources") or plugins & lint.RESOURCE_PLUGINS:
        accessor = os.path.join(output, "resource_bundle_accessor.swift")
        with open(accessor, "w") as handle:
            handle.write(lint.RESOURCES)
        files.append(accessor)
    if "AppDataPlugin" in plugins:
        generated = os.path.join(output, "AppData.swift")
        subprocess.run([sys.executable, "-X", "utf8", "-B", os.path.join(ROOT, "tools/loom-bindings"), "--app-data",
                        os.path.join(ROOT, "packages/LoomTelegram/Sources/LoomTelegram/Resources/TelegramLibraries.json"), generated], check=True)
        files.append(generated)
    mode = [] if "-swift-version" in module.settings("swift") else ["-swift-version", "6" if module.view.startswith("6") else "5"]
    command = [*TARGET, *mode, "-module-name", module.identifier, "-wmo", "-Onone", "-enable-testing", "-parse-as-library", "-suppress-warnings", "-no-color-diagnostics",
               "-package-name", re.sub(r"\W", "_", module.package).lower(), "-DSWIFT_PACKAGE", "-DDEBUG", *module.settings("swift"), *includes, *TOLERANT,
               "-emit-module", "-emit-module-path", os.path.join(output, module.identifier + ".swiftmodule"), *files]
    arguments = os.path.join(output, "arguments")
    with open(arguments, "w") as handle:
        handle.write("\n".join(json.dumps(argument) for argument in command))
    done = subprocess.run([SWIFTC, "@" + arguments], capture_output=True, text=True, errors="replace")
    text = done.stderr + done.stdout
    with open(os.path.join(output, "log"), "w") as handle:
        handle.write(text)
    made = os.path.exists(os.path.join(output, module.identifier + ".swiftmodule"))
    return made, errors(text), text


def clang_flags(module, output):
    folder = module.path if module.kind == "system" else os.path.join(module.path, module.record.get("publicHeadersPath") or "include")
    modulemap = os.path.join(folder, "module.modulemap")
    if not os.path.isfile(modulemap):
        headers = [name for name in (f"{module.identifier}.h", f"{module.identifier}/{module.identifier}.h") if os.path.isfile(os.path.join(folder, name))]
        umbrella = f'umbrella header "{os.path.join(folder, headers[0])}"' if headers else f'umbrella "{folder}"'
        modulemap = os.path.join(output, "module.modulemap")
        with open(modulemap, "w") as handle:
            handle.write(f"module {module.identifier} {{\n    {umbrella}\n    export *\n}}\n")
    return ["-Xcc", "-fmodule-map-file=" + modulemap, "-I" + folder]


class Build:
    def __init__(self, root):
        self.graph = lint.Graph(root, os.path.join(WORK, "cache"), ENGINE, {}, {})
        ring = next((key for key, module in self.graph.modules.items() if module.name == "RingBuffer" and self.graph.ours(key[0])), None)
        for module in self.graph.modules.values():
            if "RingBuffer" in module.unknown and ring:
                module.needs.append(ring)
        self.start = next(key for key, module in self.graph.modules.items() if module.name == FEATURE)
        self.flags, self.results = {}, {}

    def closure(self, start):
        found, pending = [], list(self.graph.modules[start].needs)
        while pending:
            key = pending.pop()
            if key not in found:
                found.append(key)
                pending += self.graph.modules[key].needs
        return found

    def make(self, key, folder):
        module = self.graph.modules[key]
        output = os.path.join(WORK, folder, module.identifier)
        shutil.rmtree(output, ignore_errors=True)
        os.makedirs(output)
        includes = [flag for need in sorted(self.closure(key)) for flag in self.flags[need]]
        started = time.time()
        if any(path.endswith(".swift") for path in (module.files() if os.path.isdir(module.path) else [])):
            made, found, text = compile_swift(module, output, includes)
            self.flags[key] = ["-I" + output]
        else:
            made, found, text = True, {}, ""
            self.flags[key] = clang_flags(module, output)
        self.results[key] = (made, found, text, time.time() - started)
        count = sum(map(len, found.values()))
        if not made or count or time.time() - started > 20:
            print(f"{module.package}/{module.name}: {'module' if made else 'NO MODULE'}, {count} errors, {time.time() - started:.0f} s", *[f"  {name}: {line[:160]}" for name, lines in list(found.items())[:4] for line in lines[:1]], sep="\n", flush=True)

    def dependencies(self, jobs):
        waiting = {key: set(self.graph.modules[key].needs) for key in self.closure(self.start)}
        with concurrent.futures.ThreadPoolExecutor(jobs) as pool:
            running = {}
            while waiting or running:
                for key in [key for key, needs in waiting.items() if not needs]:
                    del waiting[key]
                    running[pool.submit(self.make, key, "modules")] = key
                for done in concurrent.futures.wait(running, return_when=concurrent.futures.FIRST_COMPLETED).done:
                    done.result()
                    key = running.pop(done)
                    for needs in waiting.values():
                        needs.discard(key)


def main():
    started = time.time()
    build = Build(ROOT)
    keys = build.closure(build.start)
    print(len(keys), "modules, reading took", round(time.time() - started), "s", flush=True)
    build.dependencies(max(2, os.cpu_count() or 2))
    broken = {build.graph.modules[key].name: sum(map(len, build.results[key][1].values())) for key in keys if build.results[key][1] or not build.results[key][0]}
    build.make(build.start, "after")
    after = build.results[build.start]
    module = build.graph.modules[build.start]
    module.path = module.path.replace(ROOT, BASE, 1)
    build.make(build.start, "before")
    before = build.results[build.start]
    fresh = [(name, line) for name, lines in after[1].items() for line in lines if line not in before[1].get(name, [])]
    version = subprocess.run([SWIFTC, "--version"], capture_output=True, text=True).stdout.splitlines()[0]
    text = [version, os.path.basename(SDK) or "no SDK", f"{len(keys)} modules below {FEATURE}, {len(broken)} of them with errors: {broken}",
            f"{FEATURE} with the change: {sum(map(len, after[1].values()))} errors, module {after[0]}", f"{FEATURE} on loom: {sum(map(len, before[1].values()))} errors, module {before[0]}",
            f"new errors: {fresh or 'none'}", f"packages this Xcode cannot read: {skipped or 'none'}", *[f"  {name}: {line[:200]}" for name, lines in after[1].items() for line in lines[:4]], f"{time.time() - started:.0f} s"]
    bad = bool(fresh) or not after[0]
    annotate("error" if bad else "notice", "Mac module " + FEATURE, "\n".join(text))
    print("\n".join(text))
    return int(bad)


if __name__ == "__main__":
    sys.exit(main())
