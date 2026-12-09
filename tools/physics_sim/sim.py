import math
TAU=math.tau
def lerp(a,b,t): return a+(b-a)*t
def clamp(x,a,b): return max(a,min(b,x))
def smoothstep(a,b,x):
    t=clamp((x-a)/(b-a),0,1); return t*t*(3-2*t)
SX=[0,.2,.4,.6,.8,.9,1.0]; SY=[.55,.72,.9,1.0,.95,.85,.70]
class DT:
    def __init__(s,power,eng):
        s.gears=eng['gears'];s.rev=eng['reverse'];s.final=eng['final'];s.idle=eng['idle'];s.limit=eng['limit'];s.shift_up=min(eng['shift'],s.limit-300)
        s.shift_down=2800;s.launch=3200;s.Ie=0.22;s.gear=1;s.reverse=False;s.locked=True
        s.peak=1;best=0
        for i in range(41):
            x=i/40;best=max(best,s.curve(x*s.limit)*x*s.limit*TAU/60)
        s.peak=power/best;s.cap=s.peak*1.4
        s.rpm=s.idle;s.om=s.idle*TAU/60;s.wait=0;s.kick=0;s.was=False;s.slip=False;s.limiter=False
    def curve(s,r):
        x=clamp(r/s.limit,0,1)
        for i in range(1,len(SX)):
            if x<=SX[i]:
                t=(x-SX[i-1])/(SX[i]-SX[i-1]);return lerp(SY[i-1],SY[i],t)*s.peak
        return SY[-1]*s.peak
    def ratio(s): return (s.rev if s.reverse else s.gears[s.gear-1])*s.final
    def rig(s,w,g): return abs(w)*s.gears[g-1]*s.final*60/TAU
    def et(s,thr,om,lo):
        r=om*60/TAU
        if r>=s.limit-30: return -s.peak*0.12
        br=s.peak*0.18*clamp(om/lo,0,1)
        return s.curve(r)*thr-br*(1-thr)
    def step(s,thr,wo,wr,clutch,sliding,dt,go=None):
        go=wo if go is None else go
        if wr!=s.reverse: s.reverse=wr;s.gear=1
        s.wait=max(s.wait-dt,0);s.kick=max(s.kick-dt,0)
        down=clutch>.5 or s.wait>0
        if s.was and not down and clutch<=.5:
            if s.om*60/TAU>s.launch: s.kick=0.7
        s.was=clutch>.5
        if not s.reverse and s.wait<=0:
            now=s.rig(go,s.gear)
            if now>s.shift_up and s.gear<len(s.gears) and not(sliding and thr>.3): s.gear+=1;s.wait=.22
            elif s.gear>1 and now<s.shift_down: s.gear-=1;s.wait=.22
            elif s.gear>1 and thr>.9 and s.rig(go,s.gear-1)<s.shift_up*.93 and now<s.limit*.55: s.gear-=1;s.wait=.22
        R=s.ratio();ws=wo*R;io=s.idle*TAU/60;lo=s.limit*TAU/60;inertia=0;drive=0
        if down:
            s.locked=False;s.slip=True
            f=s.et(thr,s.om,lo);s.om=clamp(s.om+f*dt/s.Ie,io,lo)
        else:
            if not s.slip and ws>=io*.9:
                s.locked=True;s.om=clamp(ws,io,lo*1.05);drive=s.et(thr,s.om,lo);inertia=s.Ie*R*R
                if abs(drive)>s.cap: s.slip=True;s.locked=False;drive=math.copysign(s.cap,drive);inertia=0
            else:
                s.locked=False;s.slip=True
                tgt=max(ws,lerp(io,s.launch*TAU/60,thr));tq=s.et(thr,s.om,lo)
                if s.kick>0 and s.om>ws+20:
                    drive=s.cap;s.om=clamp(s.om+(tq-drive)*dt/s.Ie,max(ws,io),lo)
                else:
                    drive=clamp(max(tq,0),0,s.cap);s.om=lerp(s.om,tgt,min(dt*10,1))
                if abs(s.om-ws)<25 and s.kick<=0 and ws>=io*.9: s.slip=False
        s.rpm=s.om*60/TAU;s.limiter=s.rpm>=s.limit-30 and thr>.5
        if down: return 0,0
        return drive*R*.9, inertia*.9
def grip_curve(s,slide):
    return 2*s-s*s if s<=1 else lerp(1,slide,smoothstep(1,3,s))
def combined(Fz,kappa,alpha,grip,pk,pa,slide):
    nx,ny=kappa/pk,alpha/pa;a=math.hypot(nx,ny)
    if a<1e-6: return 0,0
    st=grip_curve(a,slide)*grip*Fz
    return nx/a*st, -ny/a*st

class Car:
    def __init__(s,spec):
        s.sp=spec;s.dt=DT(spec['power'],spec['engine'])
        s.u=s.v=s.r=0.0;s.om=[0.0]*4;s.steer=0;s.ax=s.ay=0;s.x=s.y=s.head=0.0;s.info=[];s.thr_eff=0
    def step(s,dt,thr,brake,steer_in,hb,clutch,reverse=False):
        sp=s.sp;m=sp['mass'];a=-sp['front'];b=sp['rear'];L=a+b;h=0.5;tw=sp['half_track']*2
        speed=s.u
        limit=min(sp['max_steer'],math.atan(L*sp['grip_acc']/max(speed*speed,1))+sp['allow'])
        vfr=s.v-s.r*a
        aligned=0
        if speed>2: aligned=clamp(-math.atan2(vfr,s.u),-sp['max_steer'],sp['max_steer'])
        if steer_in*aligned>0: limit=min(sp['max_steer'],max(limit,abs(aligned)+.04))
        tgt=steer_in*limit
        if steer_in==0: tgt=aligned*sp['self_align']
        rate=sp['out'] if abs(tgt)<abs(s.steer) else sp['in']
        s.steer+=clamp(tgt-s.steer,-rate*dt,rate*dt)
        W=m*9.81
        dl=m*s.ax*h/L;dlat=m*s.ay*h/tw
        Fz=[W*b/L/2-dl/2+dlat*0.55/2*0+dlat*.55, W*b/L/2-dl/2-dlat*.55, W*a/L/2+dl/2+dlat*.45, W*a/L/2+dl/2-dlat*.45]
        Fz=[max(f,50) for f in Fz]
        dirn=-1 if reverse else 1
        fds=sp['fds'];w=[fds/2,fds/2,(1-fds)/2,(1-fds)/2]
        wo=sum(s.om[i]*w[i] for i in range(4))/sum(w)
        sl=abs(s.v)/max(abs(s.u),1)>.2 and s.u>4
        out=s.dt.step(thr,wo*dirn,reverse,clutch,sl,dt,math.hypot(s.u,s.v)/sp['rad']*dirn)
        T=out[0]*dirn;refl=out[1]
        tq=[0]*4
        for ax in range(2):
            sh=fds if ax==0 else 1-fds;t=T*sh
            if abs(t)<.001: continue
            l=ax*2;spread=s.om[l]-s.om[l+1];most=sp['diff_power']*abs(t)*.5+sp['diff_pre']
            c=clamp(spread*30,-most,most);tq[l]=t*.5-c;tq[l+1]=t*.5+c
        Fbx=Fby=Mz=0;s.info=[]
        for i in range(4):
            fr=i<2;r=sp['rad'];I=sp['Iw']+refl*w[i]
            d_=s.steer if fr else 0
            px=a if fr else -b;py=(-tw/2 if i%2==0 else tw/2)
            vpx=s.u+s.r*py;vpy=s.v-s.r*px
            c_,s_=math.cos(d_),math.sin(d_)
            hx,hy=c_,-s_;rx,ry=s_,c_
            vl=vpx*hx+vpy*hy;vs=vpx*rx+vpy*ry
            ms=Fz[i]/9.81;red=1/(1/ms+(r*r)/I)
            grip=sp['gf'] if fr else sp['gr'];slide=sp['sf'] if fr else sp['sr']
            om=s.om[i]
            kap=(om*r-vl)/max(abs(vl),1.5);alp=math.atan2(vs,max(abs(vl),3.0))
            fx,fy=combined(Fz[i],kap,alp,grip,sp['pkr'],sp['pka'],slide)
            ml=abs(om*r-vl)*red/dt;mS=abs(vs)*ms/dt
            fx=clamp(fx,-ml,ml);fy=clamp(fy,-mS,mS)
            rr=min(0.015*Fz[i],abs(vl)*ms/dt)
            fx-=(1 if vl>0 else -1 if vl<0 else 0)*rr
            fbx=fx*hx+fy*rx;fby=fx*hy+fy*ry
            Fbx+=fbx;Fby+=fby;Mz+=-px*fby+py*fbx
            s.info.append((kap,alp,math.hypot(kap/sp['pkr'],alp/sp['pka'])))
            om+=(tq[i]-fx*r)/I*dt
            if hb and not fr: bt=sp['hb']
            else: bt=sp['brake']*brake*(sp['fb'] if fr else 1-sp['fb'])*.5*r
            if bt>0: om-=(1 if om>0 else -1)*min(bt/I*dt,abs(om))
            s.om[i]=om
        V=math.hypot(s.u,s.v);drag=sp['drag']*V
        Fbx-=drag*s.u;Fby-=drag*s.v
        s.ax=Fbx/m;s.ay=Fby/m
        du=Fbx/m-s.v*s.r;dv=Fby/m+s.u*s.r
        s.u+=du*dt;s.v+=dv*dt;s.r+=Mz/sp['Iz']*dt
        s.head+=s.r*dt
        # world pos: forward=(cos head? ) heading ccw
        s.x+=(s.u*math.cos(s.head)+s.v*math.sin(s.head))*dt
        s.y+=(s.u*math.sin(s.head)-s.v*math.cos(s.head))*dt
COUPE=dict(mass=1220,front=-1.1609,rear=1.3091,half_track=.735,rad=.31,power=130000,
  engine={'gears':[3.3,1.95,1.36,1.0,.76],'reverse':3.4,'final':4.1,'idle':900,'shift':6400,'limit':7400},
  fds=0.0,max_steer=math.radians(33.33),grip_acc=6.5,allow=math.radians(.5),self_align=.55,**{'in':2.8,'out':4.0},
  diff_power=.7,diff_pre=60,gf=1.15,gr=1.05,sf=.92,sr=.86,pkr=.12,pka=.14,Iw=1.1,hb=2200,brake=12200,fb=.64,drag=.42,Iz=2091.4)
