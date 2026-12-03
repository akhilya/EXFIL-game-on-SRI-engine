# genweapons.py — генерирует low-poly OBJ вьюмоделей оружия EXFIL.
# Геометрия в метрах, ствол смотрит в +Z; player_controller поворачивает на pi в -Z камеры.
import math, json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'exfil' / 'content' / 'models' / 'weapons'
OUT.mkdir(parents=True, exist_ok=True)

def rx(a):
    c,s=math.cos(a),math.sin(a)
    return ((1,0,0),(0,c,-s),(0,s,c))
def ry(a):
    c,s=math.cos(a),math.sin(a)
    return ((c,0,s),(0,1,0),(-s,0,c))
def rz(a):
    c,s=math.cos(a),math.sin(a)
    return ((c,-s,0),(s,c,0),(0,0,1))
def matmul(A,B):
    return tuple(tuple(sum(A[i][k]*B[k][j] for k in range(3)) for j in range(3)) for i in range(3))
def apply(M,v):
    return tuple(M[i][0]*v[0]+M[i][1]*v[1]+M[i][2]*v[2] for i in range(3))
def add(a,b): return tuple(a[i]+b[i] for i in range(3))
def norm(v):
    l=math.sqrt(sum(x*x for x in v)) or 1
    return tuple(x/l for x in v)

class Mesh:
    def __init__(self):
        self.v=[]; self.vt=[]; self.vn=[]; self.f=[]
    def quad(self, pts, n):
        # OBJ f v/vt/vn: движок ждёт согласованные индексы. Как и kit-меши,
        # дублируем нормаль и uv на каждую вершину грани.
        base=len(self.v)+1
        nn=norm(n)
        for p in pts:
            self.v.append(p); self.vt.append((0.0,0.0)); self.vn.append(nn)
        self.f.append([base,base+1,base+2,base+3])
    def tri(self, pts, n):
        base=len(self.v)+1
        nn=norm(n)
        for p in pts:
            self.v.append(p); self.vt.append((0.0,0.0)); self.vn.append(nn)
        self.f.append([base,base+1,base+2])
    def box(self, center, size, rot=None):
        rot=rot or ((1,0,0),(0,1,0),(0,0,1))
        sx,sy,sz=(x/2 for x in size)
        local=[(-sx,-sy,-sz),(sx,-sy,-sz),(sx,sy,-sz),(-sx,sy,-sz),
               (-sx,-sy,sz),(sx,-sy,sz),(sx,sy,sz),(-sx,sy,sz)]
        p=[add(center,apply(rot,q)) for q in local]
        axes=[apply(rot,(1,0,0)),apply(rot,(0,1,0)),apply(rot,(0,0,1))]
        # порядок обхода подобран для внешних нормалей; двусторонняя вьюмодель прощает мелкие ошибки
        self.quad([p[4],p[5],p[6],p[7]], axes[2])
        self.quad([p[1],p[0],p[3],p[2]], tuple(-x for x in axes[2]))
        self.quad([p[5],p[1],p[2],p[6]], axes[0])
        self.quad([p[0],p[4],p[7],p[3]], tuple(-x for x in axes[0]))
        self.quad([p[6],p[2],p[3],p[7]], axes[1])
        self.quad([p[0],p[1],p[5],p[4]], tuple(-x for x in axes[1]))
    def cyl_z(self, center, radius, length, sides=8):
        z0,z1=center[2]-length/2,center[2]+length/2
        ring0=[]; ring1=[]
        for i in range(sides):
            a=math.tau*i/sides
            x=center[0]+math.cos(a)*radius; y=center[1]+math.sin(a)*radius
            ring0.append((x,y,z0)); ring1.append((x,y,z1))
        for i in range(sides):
            j=(i+1)%sides
            nx=(ring0[i][0]+ring0[j][0])/2-center[0]; ny=(ring0[i][1]+ring0[j][1])/2-center[1]
            self.quad([ring0[i],ring0[j],ring1[j],ring1[i]],(nx,ny,0))
        for i in range(1,sides-1):
            self.tri([ring0[0],ring0[i],ring0[i+1]],(0,0,-1))
            self.tri([ring1[0],ring1[i+1],ring1[i]],(0,0,1))
    def write(self,path):
        with open(path,'w',encoding='utf-8') as f:
            for v in self.v: f.write('v %.5f %.5f %.5f\n'%v)
            for t in self.vt: f.write('vt %.4f %.4f\n'%t)
            for n in self.vn: f.write('vn %.5f %.5f %.5f\n'%n)
            for face in self.f:
                f.write('f '+' '.join(f'{i}/{i}/{i}' for i in face)+'\n')

def write_pair(name, metal, organic, gloves):
    for suffix,mesh in (('metal',metal),('organic',organic),('gloves',gloves)):
        path=OUT/f'{name}_{suffix}.obj'
        mesh.write(path)

def ak():
    metal=Mesh(); wood=Mesh(); gloves=Mesh()
    # ствольная коробка, крышка, ствол, газовая трубка, мушка и дульник
    metal.box((0,0,0.02),(0.070,0.095,0.34))
    metal.box((0,0.052,0.03),(0.060,0.022,0.30))
    metal.cyl_z((0,0.025,0.49),0.014,0.55,10)
    metal.cyl_z((0,0.067,0.38),0.010,0.28,8)
    metal.cyl_z((0,0.025,0.79),0.022,0.075,8)
    metal.box((0,0.090,0.59),(0.018,0.070,0.025))
    metal.box((0,0.082,-0.05),(0.050,0.030,0.050)) # прицельная планка
    # рукоятка и магазин — металл/пластик в metal, угол вперёд у магазина
    metal.box((0,-0.105,-0.075),(0.052,0.145,0.065),rx(math.radians(-18)))
    metal.box((0,-0.145,0.075),(0.055,0.205,0.080),rx(math.radians(24)))
    metal.box((0,-0.225,0.115),(0.052,0.080,0.072),rx(math.radians(24)))
    # кисти в перчатках: правая на рукоятке, левая под цевьём
    gloves.box((0.012,-0.105,-0.070),(0.075,0.082,0.090),rx(math.radians(-18)))
    gloves.box((-0.008,-0.060,0.305),(0.082,0.070,0.105),rx(math.radians(4)))
    # деревянные цевьё и приклад
    wood.box((0,-0.005,0.315),(0.080,0.075,0.235))
    wood.box((0,-0.025,-0.285),(0.074,0.105,0.300),rx(math.radians(5)))
    wood.box((0,-0.055,-0.410),(0.070,0.120,0.090),rx(math.radians(5)))
    return metal,wood,gloves

def pm():
    metal=Mesh(); org=Mesh(); gloves=Mesh()
    # компактный пистолет: затвор, рамка, ствол, мушка, спусковая скоба
    metal.box((0,0.025,0.035),(0.060,0.065,0.245))
    metal.box((0,-0.018,0.010),(0.050,0.045,0.190))
    metal.cyl_z((0,0.030,0.175),0.011,0.055,8)
    metal.box((0,0.075,0.125),(0.014,0.025,0.020))
    metal.box((0,-0.060,0.075),(0.012,0.070,0.018),rx(math.radians(-8)))
    gloves.box((0.010,-0.105,-0.045),(0.072,0.085,0.080),rx(math.radians(-18)))
    # рукоятка с наклоном назад
    org.box((0,-0.105,-0.045),(0.055,0.155,0.072),rx(math.radians(-18)))
    org.box((0,-0.168,-0.070),(0.058,0.030,0.080),rx(math.radians(-18)))
    return metal,org,gloves

def shotgun():
    metal=Mesh(); wood=Mesh(); gloves=Mesh()
    # помповый обрез: два читаемых трубчатых объёма, цевьё, приклад
    metal.cyl_z((0,0.035,0.35),0.020,0.70,10)
    metal.cyl_z((0,-0.005,0.32),0.015,0.58,8)
    metal.box((0,0.010,-0.055),(0.072,0.085,0.190))
    metal.box((0,0.082,0.64),(0.016,0.035,0.022))
    metal.box((0,-0.075,-0.08),(0.045,0.070,0.045))
    gloves.box((0.012,-0.095,-0.075),(0.074,0.080,0.082),rx(math.radians(-12)))
    gloves.box((-0.006,-0.055,0.235),(0.080,0.066,0.100))
    wood.box((0,-0.005,0.235),(0.070,0.060,0.170))
    wood.box((0,-0.030,-0.270),(0.070,0.095,0.270),rx(math.radians(6)))
    wood.box((0,-0.058,-0.385),(0.068,0.110,0.085),rx(math.radians(6)))
    return metal,wood,gloves

pairs={'weapon_ak':ak(), 'weapon_pm':pm(), 'weapon_shotgun':shotgun()}
fixed={
 'weapon_ak_metal.obj':'a11f0000-0001-4000-8000-000000000001',
 'weapon_ak_organic.obj':'a11f0000-0001-4000-8000-000000000002',
 'weapon_pm_metal.obj':'a11f0000-0001-4000-8000-000000000003',
 'weapon_pm_organic.obj':'a11f0000-0001-4000-8000-000000000004',
 'weapon_shotgun_metal.obj':'a11f0000-0001-4000-8000-000000000005',
 'weapon_shotgun_organic.obj':'a11f0000-0001-4000-8000-000000000006',
 'weapon_ak_gloves.obj':'a11f0000-0001-4000-8000-000000000007',
 'weapon_pm_gloves.obj':'a11f0000-0001-4000-8000-000000000008',
 'weapon_shotgun_gloves.obj':'a11f0000-0001-4000-8000-000000000009',
}
for name,(metal,org,gloves) in pairs.items():
    write_pair(name,metal,org,gloves)
    for suffix in ('metal','organic','gloves'):
        fn=f'{name}_{suffix}.obj'
        meta={'centerOnLoad':False,'id':fixed[fn],'kind':'mesh','version':1}
        (OUT/(fn+'.meta')).write_text(json.dumps(meta,indent=2)+'\n',encoding='utf-8')
print('generated', len(pairs)*3, 'weapon meshes')
