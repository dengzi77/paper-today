import math, struct, sys, zlib
from pathlib import Path

def mix(a,b,t): return tuple(round(x+(y-x)*t) for x,y in zip(a,b))
def rounded(x,y,x0,y0,x1,y1,r):
    dx=x-min(max(x,x0+r),x1-r); dy=y-min(max(y,y0+r),y1-r)
    return dx*dx+dy*dy<=r*r
def png(n):
    bg1=(118,106,79); bg2=(53,61,47)
    cream1=(255,247,219); cream2=(239,217,160)
    data=bytearray()
    for j in range(n):
        data.append(0)
        y=(j+.5)*512/n
        for i in range(n):
            x=(i+.5)*512/n
            if not rounded(x,y,35,35,477,477,98):
                data.extend((0,0,0,0)); continue
            c=mix(bg1,bg2,(y*.8+x*.2)/512)
            if rounded(x-5,y-10,133,88,379,420,12): c=mix(c,(31,36,23),.40)
            tp=1-abs(((x-130) % 28)-14)/14
            if 132<=x<=380 and 88+9*tp<=y<=419-10*tp:
                c=mix(cream1,cream2,(y-87)/350)
                if (145<=y<=164 and 159<=x<=286) or (183<=y<=193 and 159<=x<=350):
                    c=(82,63,42)
                if (y>=222 and y<=231 and 159<=x<=350 and int(x/13)%2==0):
                    c=(167,135,89)
                if 255<=y<=280 and 160<=x<=185:
                    dy=y-267; dx=x-172
                    if (dx*dx+dy*dy)<=140: c=(87,111,75)
                    if (dx*dx+dy*dy)<=112 and ((-7<=dx<=0 and abs(dy-(dx+5))<1.6) or (0<=dx<=8 and abs(dy+(dx-4))<1.6)): c=cream1
                if 264<=y<=274 and 199<=x<=337: c=(90,72,48)
                if 297<=y<=305 and 159<=x<=350: c=(148,118,82)
                if 337<=y<=377 and 174<=x<=336 and int((x-174)/3)%9 in (0,1,3,6,7): c=(81,64,43)
            data.extend((*c,255))
    def chunk(t,d): return struct.pack("!I",len(d))+t+d+struct.pack("!I",zlib.crc32(t+d)&0xffffffff)
    return b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack("!IIBBBBB",n,n,8,6,0,0,0))+chunk(b"IDAT",zlib.compress(data,9))+chunk(b"IEND",b"")
elements=[]
for n,name in [(128,b"ic07"),(256,b"ic08"),(512,b"ic09")]:
    p=png(n); elements.append(name+struct.pack("!I",len(p)+8)+p)
raw=b"".join(elements)
Path(sys.argv[1]).write_bytes(b"icns"+struct.pack("!I",len(raw)+8)+raw)

