# Draws the app icon: a film reel in five colours on black, from plain geometry. python3 tool/icon.py out.png
import sys,numpy as np
from PIL import Image
N=2048;y,x=np.mgrid[0:N,0:N].astype(np.float32)/N
H=lambda h:np.array([int(h[i:i+2],16)/255 for i in(0,2,4)],np.float32)
def make(out,cols=('FF3B30','FF9A1F','FFD93B','1FC8A5','3B82F6'),tail=False,gloss=True,R=.365,white=False,cx=.5,cy=.5):
    n=len(cols);img=np.ones((N,N,3),np.float32)*(H('1C1C1F')*(1-y[...,None])+H('050506')*y[...,None])
    def put(d,c,a=1.0):
        nonlocal img
        m=np.clip(.5-d*N,0,1)[...,None]*(a if np.isscalar(a) else a[...,None]);img=img*(1-m)+np.clip(c,0,1)*m
    X,Y=x-cx,y-cy;r=np.hypot(X,Y);t0=-np.pi/2
    light=(1.10-.38*(Y/R+.0)*.5-.10*(X/R))[...,None] if gloss else 1
    if tail:
        w=.115; d=np.maximum(np.maximum(cx-x,np.abs(y-(cy+R-w/2))-w/2),x-2)
        put(d,H('F4EFE6')*light)
        for i in range(9):
            hx=cx+.10+i*.075; put(np.maximum(np.abs(x-hx)-.019,np.abs(y-(cy+R-w/2))-.026)-.004,H('0B0B0D'))
    if tail: put(r-R-.018,H('0B0B0D'))
    for i,c in enumerate(cols):
        a=t0+2*np.pi*i/n; h=np.pi/n; g=.0125
        u=X*np.cos(a)+Y*np.sin(a); v=np.abs(-X*np.sin(a)+Y*np.cos(a))
        wedge=v*np.cos(h)-u*np.sin(h)+g
        hole=np.hypot(X-.222*np.cos(a),Y-.222*np.sin(a))-.074
        d=np.maximum(np.maximum(np.maximum(r-R,wedge),-hole),.088-r)
        put(d,H('F6F3EC') if False else H(c)*light)
        if gloss: # a lit rim along the outer edge
            put(np.maximum(np.maximum(np.abs(r-R+.007)-.003,wedge+.004),0*r-1),H('FFFFFF'),.55*np.clip(-(Y+X*.4)/R,0,1))
    put(r-.056,H('F7F4EE')*light)
    put(r-.020,H('0B0B0D'))
    Image.fromarray((np.clip(img,0,1)*255).astype('uint8')).resize((1024,1024),Image.LANCZOS).save(out)
if __name__=='__main__': make(sys.argv[1])
