import sys, os, re, glob, shutil
src, dest = sys.argv[1], sys.argv[2]
def h(c): return [int(c[i:i+2],16)/255 for i in (1,3,5)]
def mix(a,b,p): return "#"+"".join("%02x"%int((x*(1-p)+y*p)*255+.5) for x,y in zip(h(a),h(b)))
bg,fg="#fbf1c7","#3c3836"; main="#076678"
role={"icon_main":main,"icon_main_end":mix(main,bg,.3),"icon_mark":"#b57614","icon_paper":bg,
 "icon_body":"#ebdbb2","icon_edge":"#a89984","icon_ink":"#7c6f64","icon_shadow":mix("#d5c4a1",fg,.35),
 "icon_contrast":fg,"icon_red":"#9d0006","icon_orange":"#af3a03"}
apps=os.path.join(dest,"scalable","apps"); os.makedirs(apps,exist_ok=True)
n=0
for f in glob.glob(os.path.join(src,"*.svg.tpl")):
    t=open(f).read()
    t=re.sub(r"\{\{\s*(\w+)\s*\}\}",lambda m:role[m.group(1)],t)
    open(os.path.join(apps,os.path.basename(f)[:-4]),"w").write(t); n+=1
for f in glob.glob(os.path.join(src,"*.svg")): shutil.copy(f,apps); n+=1
open(os.path.join(dest,"index.theme"),"w").write("""[Icon Theme]
Name=Omarchy Papercraft Gruvbox Light
Comment=Iconos Papercraft de Omarchy en colores Gruvbox claro
Inherits=Yaru-olive,Yaru,hicolor
Directories=scalable/apps

[scalable/apps]
Size=48
MinSize=8
MaxSize=512
Type=Scalable
Context=Applications
""")
print(n,"iconos", role)
