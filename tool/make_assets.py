from PIL import Image, ImageDraw
import pathlib
A=pathlib.Path(__file__).resolve().parent.parent/"assets"
A.mkdir(parents=True,exist_ok=True)
(pathlib.Path(__file__).resolve().parent.parent/"windows/runner/resources").mkdir(parents=True,exist_ok=True)
def logo(size, fg, bg=None, inset=0.0):
    S=size*4; im=Image.new("RGBA",(S,S),(0,0,0,0)); d=ImageDraw.Draw(im)
    if bg: d.rounded_rectangle([0,0,S-1,S-1],radius=int(S*0.22),fill=bg)
    # map viewBox 0..100 to inset..1-inset
    def X(v): return (inset+(1-2*inset)*v/100)*S
    w=max(2,int(4.5/100*(1-2*inset)*S))
    # brackets: paths with rounded corner r6
    # draw as lines + arc approx: polyline points
    import math
    def bracket(cx,cy,sx,sy):
        # corner at (cx,cy) arms length 22, radius 6: start (cx, cy+sy*22) -> arc -> (cx+sx*22, cy)
        pts=[]
        pts.append((X(cx),X(cy+sy*22)))
        pts.append((X(cx),X(cy+sy*6)))
        for i in range(1,8):
            a=i/8*math.pi/2
            # center of arc
            ccx,ccy=cx+sx*6,cy+sy*6
            px=ccx-sx*6*math.cos(a); py=ccy-sy*6*math.sin(a) if False else ccy-sy*6*(1-math.sin(a))-0
            # simpler param: angle from vertical to horizontal
            px=ccx-sx*6*math.cos(a); py=ccy-sy*6*math.cos(a) if False else cy+sy*6*(1-math.sin(a))
            pts.append((X(px),X(py)))
        pts.append((X(cx+sx*22),X(cy)))
        d.line(pts,fill=fg,width=w,joint="curve")
        for p in [pts[0],pts[-1]]: d.ellipse([p[0]-w/2,p[1]-w/2,p[0]+w/2,p[1]+w/2],fill=fg)
    bracket(14,14,1,1); bracket(86,14,-1,1); bracket(86,86,-1,-1); bracket(14,86,1,-1)
    for (cx,cy) in [(40,40),(40,62)]:
        r=7/100*(1-2*inset)*S
        d.ellipse([X(cx)-r,X(cy)-r,X(cx)+r,X(cy)+r],outline=fg,width=w)
    for p in [((46,45),(68,64)),((46,57),(68,38))]:
        d.line([(X(p[0][0]),X(p[0][1])),(X(p[1][0]),X(p[1][1]))],fill=fg,width=w)
        for q in p: d.ellipse([X(q[0])-w/2,X(q[1])-w/2,X(q[0])+w/2,X(q[1])+w/2],fill=fg)
    return im.resize((size,size),Image.LANCZOS)

logo(512,(255,255,255,255),(10,10,10,255),0.13).save(A/"conkframe.png")
logo(256,(255,255,255,255),None,0.02).save(A/"conkframe-logo-white.png")
logo(256,(10,10,10,255),None,0.02).save(A/"conkframe-logo-black.png")
sizes=[16,24,32,48,64,128,256]
imgs=[logo(s,(255,255,255,255),(10,10,10,255),0.13) for s in sizes]
imgs[-1].save(A/"conkframe.ico",sizes=[(s,s) for s in sizes])
print("logo ok")
import shutil
shutil.copy(A/"conkframe.ico", pathlib.Path(__file__).resolve().parent.parent/"windows/runner/resources/app_icon.ico")
print("assets ok")
