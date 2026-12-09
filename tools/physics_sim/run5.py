import sys;sys.path.insert(0,'.')
from sim import *
import math
def trial(thr_hold,kp,kd,tb,hbtime=0.2,u0=80,gear=3,T=9,verbose=False,rate_limit=None):
    c=Car(COUPE);dt=1/120;c.u=u0/3.6
    for i in range(4): c.om[i]=c.u/.31
    c.dt.gear=gear;c.dt.om=c.u/.31*COUPE['engine']['gears'][gear-1]*4.1
    thr_s=0.6;t=0;res=[];prev=0;minu=1e9;maxbeta=0
    st_cmd=0
    while t<T:
        beta=math.atan2(c.v,max(abs(c.u),1));db=(beta-prev)/dt;prev=beta
        if t<1: thr,st,hb=0.6,0,False
        elif t<1.5: thr,st,hb=0.3,1.0,False
        elif t<1.5+hbtime: thr,st,hb=1.0,0,True
        else: thr,st,hb=thr_hold,clamp(-(kp*(beta-tb)+kd*db),-1,1),False
        thr_s+=clamp(thr-thr_s,-6*dt,4*dt)
        c.step(dt,thr_s,0,st,hb,0);t+=dt
        if t>3: minu=min(minu,c.u*3.6);maxbeta=max(maxbeta,abs(beta))
        if verbose and abs(t*4-round(t*4))<dt*2: print(round(t,2),round(c.u*3.6),round(math.degrees(beta)),round(math.degrees(c.r)),round(math.degrees(c.steer)),round(c.dt.rpm),c.dt.gear,round(c.om[2]*.31*3.6),round(max(c.info[2][2],c.info[3][2]),1))
    return minu,math.degrees(maxbeta),math.degrees(beta),c
if __name__=='__main__':
  for thr in (0.5,0.8):
    for kp in (1.0,2.0,3.0):
      for kd in (0.0,0.3,0.6):
        mu,mb,b,c=trial(thr,kp,kd,0.3)
        print(thr,kp,kd,'minspd',round(mu),'maxbeta',round(mb),'final beta',round(b))
