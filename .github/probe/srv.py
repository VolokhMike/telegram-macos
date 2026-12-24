import socket,base64,hashlib,struct,sys,time
s=socket.socket(); s.bind(("127.0.0.1",0)); s.listen(1); print(s.getsockname()[1],flush=True)
c,_=s.accept(); d=b""
while b"\r\n\r\n" not in d: d+=c.recv(4096)
key=[l.split(b": ")[1] for l in d.split(b"\r\n") if l.lower().startswith(b"sec-websocket-key")][0]
acc=base64.b64encode(hashlib.sha1(key+b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11").digest())
c.sendall(b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: "+acc+b"\r\n\r\n")
def fr(op,b): return bytes([0x80|op])+(bytes([len(b)]) if len(b)<126 else bytes([126])+struct.pack(">H",len(b)))+b
c.sendall(fr(1,b"echo:hello")+fr(2,b"\1\2\3")+fr(1,b"x"*2000)); time.sleep(1)
c.sendall(fr(8,struct.pack(">H",4001))); time.sleep(2)
