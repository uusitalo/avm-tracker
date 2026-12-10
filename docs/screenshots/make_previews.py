import math, random
from playwright.sync_api import sync_playwright
random.seed(4)
FONT = "-apple-system, 'SF Pro Rounded', 'Inter', 'Segoe UI', Roboto, sans-serif"

def spark(w, h, n=60, base=140, amp=18, color="#ff9f0a", fill=True, seed=1):
    random.seed(seed)
    vals = [base + amp*math.sin(i/7) + random.uniform(-5,5) + (i/n)*10 for i in range(n)]
    lo, hi = min(vals)-5, max(vals)+5
    pts = [(i/(n-1)*w, h-(v-lo)/(hi-lo)*h) for i,v in enumerate(vals)]
    d = "M" + " L".join(f"{x:.1f},{y:.1f}" for x,y in pts)
    area = d + f" L{w},{h} L0,{h} Z"
    gid = f"g{seed}"
    return f'''<svg width="{w}" height="{h}" viewBox="0 0 {w} {h}"><defs><linearGradient id="{gid}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{color}" stop-opacity=".45"/><stop offset="1" stop-color="{color}" stop-opacity="0"/></linearGradient></defs>{'<path d="'+area+'" fill="url(#'+gid+')"/>' if fill else ''}<path d="{d}" fill="none" stroke="{color}" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/><circle cx="{pts[-1][0]:.1f}" cy="{pts[-1][1]:.1f}" r="3.5" fill="#fff"/></svg>'''

def watch(body, bg="#000"):
    return f'''<html><body style="margin:0;background:transparent;font-family:{FONT}">
<div style="width:250px;height:306px;border-radius:62px;background:#1c1c1e;padding:14px;box-shadow:0 10px 30px rgba(0,0,0,.4);box-sizing:content-box">
<div style="width:250px;height:306px;border-radius:50px;overflow:hidden;background:{bg};color:#fff;position:relative">{body}</div></div></body></html>'''

zone = ["#8e8e93","#0a84ff","#30d158","#ffd60a","#ff9f0a","#ff453a"]
def zonebar(z=4, pos=.62):
    segs = "".join(f'<div style="flex:1;height:{7 if i==z else 5}px;border-radius:4px;background:{zone[i]};opacity:{1 if i==z else .3}"></div>' for i in range(1,6))
    return f'<div style="position:relative;display:flex;gap:3px;align-items:center;height:9px">{segs}<div style="position:absolute;left:calc({pos*100}% - 4px);width:8px;height:8px;border-radius:4px;background:#fff;box-shadow:0 0 2px #000"></div></div>'
def chip(icon, val, col):
    return f'<div style="flex:1;display:flex;gap:4px;align-items:center;justify-content:center;background:rgba(255,255,255,.12);border-radius:20px;padding:5px 6px;font-weight:600;font-size:14px"><span style="color:{col};font-size:11px">{icon}</span>{val}</div>'

GL = "background:rgba(255,255,255,.13);border:1px solid rgba(255,255,255,.22);box-shadow:inset 0 1px 0 rgba(255,255,255,.25)"
def gchip(icon, val, col):
    return f'<div style="flex:1;display:flex;gap:5px;align-items:center;justify-content:center;{GL};border-radius:20px;padding:6px;font-weight:600;font-size:14px"><span style="color:{col};font-size:11px">{icon}</span>{val}</div>'
def ecg(w=250, h=306, bpm=152):
    import math
    pts=[]
    def wave(ph):
        p=ph-math.floor(ph)
        b=lambda c,wd,a: a*math.exp(-((p-c)/wd)**2)
        return b(.18,.035,.12)+b(.305,.012,-.18)+b(.33,.014,1)+b(.36,.014,-.28)+b(.56,.06,.22)
    for k in range(0,w+1):
        tau=(k/w)*3; pts.append((k, h*0.52 - wave(tau*bpm/60)*h*0.2))
    d="M"+" L".join(f"{x},{y:.1f}" for x,y in pts)
    random.seed(5); tr=[(k/40*w, h-(0.3+0.5*math.sin(k/6)+random.uniform(-.1,.1))*h*0.16-8) for k in range(41)]
    area="M0,%d L"%h+" L".join(f"{x:.0f},{y:.0f}" for x,y in tr)+f" L{w},{h} Z"
    return f'<svg width="{w}" height="{h}" style="position:absolute;inset:0"><defs><linearGradient id="eg" x1="0" x2="1"><stop offset="0" stop-color="#ff453a" stop-opacity="0"/><stop offset=".45" stop-color="#ff453a" stop-opacity=".35"/><stop offset="1" stop-color="#ff453a" stop-opacity=".9"/></linearGradient><linearGradient id="ta" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ff453a" stop-opacity=".3"/><stop offset="1" stop-color="#ff453a" stop-opacity=".02"/></linearGradient></defs><path d="{area}" fill="url(#ta)"/><path d="{d}" fill="none" stroke="url(#eg)" stroke-width="2.2" stroke-linejoin="round"/></svg>'

def metrics_page(button):
    return watch(f'''
<div style="position:absolute;inset:0;background:linear-gradient(#ff9f0a40,#ff9f0a10 50%,#000)"></div>{ecg()}
<div style="position:relative;padding:30px 16px 0;height:276px;display:flex;flex-direction:column">
 <div style="display:flex;align-items:baseline;gap:5px"><span style="width:9px;height:9px;border-radius:5px;background:#0a84ff;display:inline-block"></span><span style="font-size:28px;font-weight:600;color:#30d158">6:21</span><span style="margin-left:auto;font-size:11px;color:#aeaeb2;font-weight:600">1:12:48</span></div>
 <div style="display:flex;gap:6px;align-items:center;margin-top:3px"><span style="font-size:11px;font-weight:800;color:#30d158;{GL};border-radius:10px;padding:3px 9px">● ROUND 3</span><span style="font-size:11px;font-weight:800;color:#ff9f0a">2K 1H</span></div>
 <div style="flex:1"></div>
 <div style="display:flex;align-items:baseline;gap:4px"><span style="color:#ff9f0a;font-size:20px">♥</span>
  <span style="font-size:50px;font-weight:800;letter-spacing:-1px;text-shadow:0 0 6px #000">152</span>
  <span style="display:flex;flex-direction:column;font-size:10px;font-weight:700;color:#8e8e93">BPM<span style="color:#ff9f0a;font-weight:900;font-size:11px">ZONE 4</span></span></div>
 {zonebar()}
 <div style="flex:1"></div>
 <div style="display:flex;gap:5px">{gchip("🚶","2.84 km","#64d2ff")}{gchip("✸","14/61","#ff453a")}</div>
 {button}
</div>''')
metrics = metrics_page(f'<div style="margin-top:6px;background:#0a84ffb0;border:1px solid #ffffff40;box-shadow:inset 0 1px 0 #ffffff50;border-radius:22px;text-align:center;padding:9px;font-weight:700;font-size:15px">★ Highlight</div>')
metrics_start = metrics_page(f'<div style="margin-top:6px;background:#30d158c0;border:1px solid #ffffff40;box-shadow:inset 0 1px 0 #ffffff50;border-radius:22px;text-align:center;padding:9px;font-weight:800;font-size:15px">▶ GAME ON</div>').replace("● ROUND 3","OFF GAME").replace('color:#30d158;'+GL,'color:#fff;'+GL).replace('<span style="font-size:11px;font-weight:800;color:#ff9f0a">2K 1H</span>','').replace('<span style="font-size:28px;font-weight:600;color:#30d158">6:21</span><span style="margin-left:auto;font-size:11px;color:#aeaeb2;font-weight:600">1:12:48</span>','<span style="font-size:28px;font-weight:600;color:#0a84ff">0:42</span>')

def tile(sym, name, col, n=0):
    badge = f'<div style="position:absolute;top:5px;right:6px;background:{col};color:#000;font-weight:900;font-size:11px;border-radius:8px;padding:0 5px">{n}</div>' if n else ""
    return f'<div style="position:relative;height:50px;border-radius:15px;{GL};display:flex;flex-direction:column;align-items:center;justify-content:center;gap:1px"><span style="color:{col};font-size:18px">{sym}</span><span style="font-size:11px;font-weight:600">{name}</span>{badge}</div>'
def res(t,col,on=False):
    return f'<div style="flex:1;text-align:center;font-size:12px;font-weight:800;border-radius:14px;padding:6px 0;background:{col if on else col+"33"};color:{"#000" if on else col}">{t}</div>'
markers = watch(f'''<div style="padding:26px 12px 0">
 <div style="display:flex;align-items:center;gap:9px;border-radius:17px;padding:8px 12px;background:#30d158c0;border:1px solid #ffffff40">
  <span style="font-size:16px">▶</span><div><div style="font-size:17px;font-weight:900">GAME ON</div><div style="font-size:11px;opacity:.9">Start round 4 · Blue</div></div></div>
 <div style="display:flex;gap:4px;align-items:center;margin-top:6px"><span style="font-size:12px;font-weight:900;color:#aeaeb2">R3</span>{res("Won","#30d158",True)}{res("Lost","#ff453a")}{res("Draw","#8e8e93")}</div>
 <div style="display:grid;grid-template-columns:1fr 1fr;gap:6px;margin-top:6px">
  {tile("✚","Hit","#ff453a",2)}{tile("☠","Kill","#ff9f0a",5)}{tile("★","Highlight","#ffd60a",7)}{tile("✎","Note","#40c8e0")}</div></div>''')

def row(sym, name, sub, fill, ink):
    return f'''<div style="display:flex;align-items:center;gap:10px;border-radius:20px;padding:8px 12px;margin-bottom:6px;{GL}">
<div style="width:34px;height:34px;border-radius:50%;background:{fill};color:{ink};display:flex;align-items:center;justify-content:center;font-size:16px;font-weight:900">{sym}</div>
<div style="flex:1"><div style="font-size:16px;font-weight:600">{name}</div>{f'<div style="font-size:11px;color:#c7c7cc">{sub}</div>' if sub else ''}</div><span style="font-size:10px;color:#8e8e93">▶</span></div>'''
start = watch(f'''<div style="padding:26px 10px 0"><div style="font-size:17px;font-weight:700;padding:0 4px 8px;color:#ffd60a">AVM Tracker</div>
{row("◎","Airsoft","Team Blue","#0a84ff","#000")}{row("▦","Airsoft indoor","Blue · no GPS","#0a84ff","#000")}{row("≈","Fishing","","#40c8e038","#40c8e0")}{row("➜","Walk","","#30d15838","#30d158")}</div>''')

countdown = watch(f'''<div style="position:absolute;inset:0;background:#1c1c1ecc;display:flex;flex-direction:column;align-items:center;justify-content:center">
<div style="font-size:14px;font-weight:600;color:#aeaeb2">Game over</div><div style="font-size:96px;font-weight:900;color:#ff453a;line-height:1">3</div><div style="font-size:11px;color:#aeaeb2">Let go to cancel</div></div>''')

def rc(sym, name, col):
    return f'<div style="display:flex;flex-direction:column;align-items:center;gap:4px"><div style="width:58px;height:58px;border-radius:50%;{GL};color:{col};display:flex;align-items:center;justify-content:center;font-size:22px;font-weight:900">{sym}</div><span style="font-size:11px;color:#aeaeb2">{name}</span></div>'
controls = watch(f'''<div style="padding:40px 12px 0"><div style="display:flex;justify-content:space-between">{rc("❚❚","Pause","#ffd60a")}{rc("✕","End","#ff453a")}{rc("💧","Lock","#64d2ff")}</div>
<div style="margin-top:14px;background:rgba(255,255,255,.08);border-radius:15px;padding:9px"><div style="font-size:13px;font-weight:700">Op. Northwind – Häämäki</div>
<div style="display:flex;gap:5px;margin-top:6px">{chip("●","±4 m","#30d158")}{chip("🔥","612 kcal","#ff9f0a")}</div></div></div>''')

# ---------- iPhone ----------
def phone(body, title=""):
    return f'''<html><body style="margin:0;background:transparent;font-family:{FONT}">
<div style="width:393px;height:852px;border-radius:58px;background:#1c1c1e;padding:12px;box-shadow:0 14px 40px rgba(0,0,0,.4)">
<div style="width:393px;height:852px;border-radius:48px;overflow:hidden;background:#000;color:#fff;position:relative">
<div style="height:54px;display:flex;justify-content:space-between;align-items:center;padding:0 32px;font-weight:600;font-size:16px"><span>14:38</span><span style="width:120px;height:34px;background:#111;border-radius:20px;margin-top:4px"></span><span>100%</span></div>
<div style="text-align:center;font-weight:600;font-size:17px;padding:6px 0 10px">{title}</div>
<div style="padding:0 16px">{body}</div></div></div></body></html>'''
card = "background:#1c1c1e;border-radius:18px;padding:14px;margin-bottom:12px"
def ptile(icon, title, val, col):
    return f'<div style="background:#1c1c1e;border-radius:16px;padding:12px"><div style="font-size:12px;color:{col}">{icon} {title}</div><div style="font-size:20px;font-weight:600;margin-top:5px;white-space:nowrap">{val}</div></div>'

def hrchart(w=329, h=170):
    random.seed(9)
    n=90; vals=[120+30*math.sin(i/9)+random.uniform(-6,6)+ (25 if 55<i<70 else 0) for i in range(n)]
    lo, hi = 90, 190
    pts=[(i/(n-1)*w, h-(v-lo)/(hi-lo)*h) for i,v in enumerate(vals)]
    d="M"+" L".join(f"{x:.1f},{y:.1f}" for x,y in pts)
    lines="".join(f'<line x1="0" x2="{w}" y1="{h-(b*190-lo)/(hi-lo)*h:.1f}" y2="{h-(b*190-lo)/(hi-lo)*h:.1f}" stroke="{zone[k+1]}" stroke-opacity=".5" stroke-dasharray="3 3"/>' for k,b in enumerate([.5,.6,.7,.8,.9]) if lo < b*190 < hi)
    return f'''<svg width="{w}" height="{h+16}"><defs><linearGradient id="hg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ff9f0a" stop-opacity=".35"/><stop offset="1" stop-color="#ff9f0a" stop-opacity="0"/></linearGradient></defs>{lines}
<path d="{d} L{w},{h} L0,{h} Z" fill="url(#hg)"/><path d="{d}" fill="none" stroke="#ff9f0a" stroke-width="2.6" stroke-linejoin="round"/>
<g fill="#8e8e93" font-size="10"><text x="0" y="{h+13}">14:25</text><text x="{w/3-10:.0f}" y="{h+13}">14:30</text><text x="{2*w/3-10:.0f}" y="{h+13}">14:35</text></g></svg>'''

def routemap(w=361,h=230):
    random.seed(3); x,y=40,190; pts=[]
    for i in range(80): x+=random.uniform(0,5); y+=random.uniform(-5,2.5); pts.append((min(w-20,x),max(20,y)))
    d="M"+" L".join(f"{a:.0f},{b:.0f}" for a,b in pts)
    trees="".join(f'<circle cx="{random.uniform(0,w):.0f}" cy="{random.uniform(0,h):.0f}" r="{random.uniform(8,22):.0f}" fill="#24452a" opacity=".8"/>' for _ in range(70))
    return f'''<svg width="{w}" height="{h}" style="border-radius:18px;display:block;margin-bottom:12px"><rect width="{w}" height="{h}" fill="#2f4a2c"/>{trees}<path d="M0,120 Q150,90 361,150" stroke="#8b7d5a" stroke-width="7" fill="none" opacity=".7"/>
<path d="{d}" stroke="#ff9f0a" stroke-width="4" fill="none" stroke-linecap="round" stroke-linejoin="round"/><circle cx="{pts[-1][0]:.0f}" cy="{pts[-1][1]:.0f}" r="7" fill="#fff" stroke="#0a84ff" stroke-width="4"/></svg>'''

live = phone(f'''
<div style="{card};display:flex;justify-content:space-between;align-items:center"><div><div style="font-weight:600">Op. Northwind – Häämäki</div><div style="font-size:12px;color:#8e8e93"><span style="color:#ff453a">●</span> Recording</div></div><div style="font-size:30px;font-weight:600">1:12:48</div></div>
<div style="{card}"><div style="display:flex;align-items:baseline;gap:6px"><span style="color:#ff9f0a;font-size:24px">♥</span><span style="font-size:58px;font-weight:800;color:#ff9f0a">152</span><span style="color:#8e8e93;font-size:20px">bpm</span><span style="margin-left:auto;text-align:right"><div style="color:#ff9f0a;font-weight:600">Zone 4</div><div style="font-size:11px;color:#8e8e93">2 s ago</div></span></div>
{hrchart()}<div style="display:flex;gap:28px;font-size:12px;color:#8e8e93;margin-top:4px"><span>Low<br><b style="color:#fff;font-size:15px">96</b></span><span>Avg<br><b style="color:#fff;font-size:15px">131</b></span><span>High<br><b style="color:#fff;font-size:15px">176</b></span><span style="margin-left:auto;align-self:end">last 15 min</span></div></div>
<div style="display:grid;grid-template-columns:1fr 1fr;gap:10px;margin-bottom:12px">{ptile("⚑","Round 3","6:21","#30d158")}{ptile("◎","Wrist shots","14 / 61","#ff453a")}{ptile("🔥","Energy","612 kcal","#ff9f0a")}{ptile("🚶","Distance","2.84 km","#64d2ff")}</div>
{routemap()}
''', "Live")

def ipath(w=329,h=240):
    legs=[(0,20),(90,9),(180,14),(90,6),(0,10),(270,15),(180,16),(90,12)]
    x=y=0; pts=[(0,0,0)]; fl=0
    for k,(hd,m) in enumerate(legs):
        if k==4: fl=1
        for s in range(int(m)):
            x+=math.sin(math.radians(hd))+random.uniform(-.1,.1); y+=math.cos(math.radians(hd))+random.uniform(-.1,.1); pts.append((x,y,fl))
    xs=[p[0] for p in pts]; ys=[p[1] for p in pts]; span=max(max(xs)-min(xs),max(ys)-min(ys)); sc=(min(w,h)-30)/span
    cx=(max(xs)+min(xs))/2; cy=(max(ys)+min(ys))/2
    P=lambda p:(w/2+(p[0]-cx)*sc, h/2-(p[1]-cy)*sc)
    grid="".join(f'<line x1="{i}" x2="{i}" y1="0" y2="{h}" stroke="#555" stroke-width=".5"/>' for i in range(0,w,int(5*sc)))+"".join(f'<line y1="{i}" y2="{i}" x1="0" x2="{w}" stroke="#555" stroke-width=".5"/>' for i in range(0,h,int(5*sc)))
    segs=""
    for f,col in [(0,"#64d2ff"),(1,"#ff9f0a")]:
        q=[P(p) for p in pts if p[2]==f]
        segs+=f'<path d="M{" L".join(f"{a:.1f},{b:.1f}" for a,b in q)}" stroke="{col}" stroke-width="3" fill="none" stroke-linecap="round"/>'
    a=P(pts[0]); b=P(pts[-1])
    return f'<svg width="{w}" height="{h}">{grid}{segs}<circle cx="{a[0]:.0f}" cy="{a[1]:.0f}" r="5" fill="#30d158"/><circle cx="{b[0]:.0f}" cy="{b[1]:.0f}" r="5" fill="#ff453a"/><text x="{w-120}" y="{h-6}" font-size="11" fill="#64d2ff">■ Floor +0</text><text x="{w-60}" y="{h-6}" font-size="11" fill="#ff9f0a">■ Floor +1</text></svg>'
def arow(sym,col,t,sub,v):
    return f'<div style="display:flex;align-items:center;gap:10px;padding:8px 0;border-top:1px solid #2c2c2e"><span style="color:{col};width:22px;text-align:center">{sym}</span><div style="flex:1"><div style="font-size:15px">{t}</div><div style="font-size:12px;color:#8e8e93">{sub}</div></div><div style="width:50px;height:4px;background:#3a3a3c;border-radius:2px"><div style="width:{v}%;height:4px;background:#0a84ff;border-radius:2px"></div></div></div>'
detail = phone(f'''
<div style="font-size:13px;color:#8e8e93;margin:0 4px 6px">INDOOR PATH (STEPS × FACING)</div>
<div style="{card}">{ipath()}<div style="font-size:11px;color:#8e8e93;margin-top:6px">Drawn from steps and the direction you faced – shape is right, it drifts a few metres. Floors from the barometer.</div></div>
<div style="font-size:13px;color:#8e8e93;margin:0 4px 6px">ACTION MOMENTS</div>
<div style="{card};padding-top:4px">{arow("🏃","#ff9f0a","Sprint","4:12 · 6 s",70)}{arow("⚡","#ffd60a","Push","9:40 · 3 s",55)}{arow("◎","#ff453a","Shot burst","11:05 · 9 s",80)}{arow("♥","#ff375f","Heart rate spike","15:30 · 25 s",60)}{arow("⏸","#8e8e93","Quiet","21:10 · 48 s",20)}</div>
''', "Hall game – Turku")

LOGO = "data:image/png;base64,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"
LOGO_IMG = f'<img src="{LOGO}" style="width:28px;height:28px">'

# start screen with the logo in the top bar (1.17.2)
start = watch(f'''<div style="padding:22px 10px 0"><div style="display:flex;align-items:center;justify-content:space-between;padding:0 4px 8px">{LOGO_IMG}<span style="font-size:17px;font-weight:700;color:#ffd60a">AVM Tracker</span></div>
{row("◎","Airsoft","Team Blue","#0a84ff","#000")}{row("▦","Airsoft indoor","Blue · no GPS","#0a84ff","#000")}{row("🎣","Fishing","Casts · reeling · fish","#40c8e038","#40c8e0")}{row("➜","Walk","","#30d15838","#30d158")}</div>''')

# fishing page (1.14+)
fishing = watch(f'''
<div style="position:absolute;inset:0;background:linear-gradient(#40c8e040,#40c8e010 50%,#000)"></div>{ecg(bpm=96)}
<div style="position:relative;padding:30px 16px 0;height:276px;display:flex;flex-direction:column">
 <div style="display:flex;align-items:baseline"><span style="font-size:24px;font-weight:600">1:48:12</span><span style="margin-left:auto;font-size:14px;font-weight:600;color:#30d158">♥ 96</span></div>
 <div style="flex:1"></div>
 <div style="display:flex;align-items:baseline;gap:6px"><span style="font-size:56px;font-weight:800;text-shadow:0 0 6px #000">47</span>
  <span style="display:flex;flex-direction:column"><span style="font-size:11px;font-weight:900;color:#8e8e93">CASTS</span><span style="font-size:12px;font-weight:800;color:#30d158">● REELING 0:07</span></span></div>
 <div style="flex:1"></div>
 <div style="display:flex;gap:5px">{gchip("⟳","12:40","#30d158")}{gchip("🐟","3","#64d2ff")}</div>
 <div style="margin-top:6px;{GL};border-radius:22px;text-align:center;padding:9px;font-weight:700;font-size:15px"><span style="color:#30d158">🐟</span> Fish!</div>
</div>''')

# teaching mode (1.16)
teach = watch(f'''<div style="padding:34px 14px 0">
 <div style="display:flex;align-items:baseline"><span style="font-size:24px;font-weight:900;color:#40c8e0">CAST NOW</span><span style="margin-left:auto;font-size:28px;font-weight:800">18</span></div>
 <div style="font-size:12px;color:#aeaeb2;margin-top:4px">Three casts or more, a couple of seconds apart</div>
 <div style="margin-top:14px;height:12px;border-radius:6px;background:rgba(255,255,255,.12)"><div style="width:62%;height:12px;border-radius:6px;background:#40c8e0"></div></div>
 <div style="font-size:11px;color:#aeaeb2;margin-top:4px">1.24 g</div>
 <div style="margin-top:16px;background:rgba(255,255,255,.08);border-radius:14px;padding:9px;font-size:11px;color:#c7c7cc">Then <b style="color:#30d158">REEL NOW</b> for 15 s – the watch sets the cast limit between your reeling and your casts.</div>
</div>''')

# settings: compact rows (1.15.3) and power (1.17)
def srow(icon, col, text, right):
    return f'<div style="display:flex;align-items:center;gap:8px;border-radius:14px;background:rgba(255,255,255,.1);padding:8px 10px;margin-bottom:5px"><span style="color:{col};font-size:13px;width:16px">{icon}</span><span style="font-size:14px;flex:1">{text}</span>{right}</div>'
def tog(on=True): return f'<span style="width:34px;height:20px;border-radius:10px;background:{"#30d158" if on else "#48484a"};position:relative"><span style="position:absolute;top:2px;{"right" if on else "left"}:2px;width:16px;height:16px;border-radius:8px;background:#fff"></span></span>'
def pm(): return '<span style="display:flex;gap:4px"><span style="width:30px;height:26px;border-radius:8px;background:rgba(255,255,255,.14);text-align:center;font-weight:900;line-height:26px">−</span><span style="width:30px;height:26px;border-radius:8px;background:rgba(255,255,255,.14);text-align:center;font-weight:900;line-height:26px">+</span></span>'
settings = watch(f'''<div style="padding:26px 10px 0"><div style="text-align:right;font-size:16px;font-weight:700;color:#ffd60a;padding:0 4px 6px">Settings</div>
{srow("♥","#ff453a",'<span style="font-size:10px;color:#8e8e93;display:block">Max HR</span><b style="font-size:16px">190</b>',pm())}
{srow("🔋","#ffd60a","Battery saver",tog(False))}
{srow("〰","#ff453a","Heartbeat line",tog(True))}
{srow("☝","#ffd60a","Double-tap screen",tog(True))}
<div style="font-size:10px;color:#8e8e93;padding:2px 4px">FISHING</div>
{srow("🎣","#40c8e0","Rod hand",'<span style="font-size:13px;color:#8e8e93">Right</span>')}
</div>''')

# iPhone: action cameras (1.18)
def camrow(icon, name, status, col, rec=False, extra=""):
    return f'''<div style="{card}"><div style="display:flex;align-items:center;gap:12px"><div style="width:40px;height:40px;border-radius:11px;background:{"#ff453a" if rec else "#48484a"};display:flex;align-items:center;justify-content:center;font-size:18px">{icon}</div>
<div style="flex:1"><div style="font-weight:600">{name}</div><div style="font-size:12px;color:{col}">{status}</div></div><span style="font-size:12px;color:#8e8e93">🔋 81%</span></div>{extra}</div>'''
def btns(a, b):
    second = ('<div style="flex:1;text-align:center;padding:10px;border-radius:22px;background:rgba(255,255,255,.14);font-weight:700">' + b + '</div>') if b else ''
    return '<div style="display:flex;gap:10px;margin-top:12px"><div style="flex:1;text-align:center;padding:10px;border-radius:22px;background:#ff453ad0;font-weight:700">' + a + '</div>' + second + '</div>'
cameras = phone(f'''
<div style="{card};display:flex;justify-content:space-between"><span>📡 Bluetooth</span><span style="color:#8e8e93">on</span></div>
{camrow("📷","OsmoAction5Pro-4F2A","● REC 3:12 · Osmo Action 5 Pro · Video","#ff453a",True,btns("■ Stop",""))}
{camrow("🎥","GoPro 8841","Connected · GoPro","#30d158",False,btns("● Record","★ HiLight"))}
<div style="{card}"><div style="display:flex;justify-content:space-between;padding:4px 0"><span>Start and stop with the watch</span>{tog(True)}</div><div style="display:flex;justify-content:space-between;padding:8px 0 4px;border-top:1px solid #2c2c2e"><span>Send GPS to DJI cameras</span>{tog(True)}</div></div>
<div style="font-size:12px;color:#8e8e93;padding:0 6px">DJI cameras get the phone's GPS 10 times a second and put it in the video.</div>
''', "Action cameras")

shots = {"watch-fishing": fishing, "watch-teach": teach, "watch-settings": settings, "iphone-cameras": cameras, "watch-metrics": metrics, "watch-peli-kay": metrics_start, "watch-markers": markers, "watch-start": start, "watch-controls": controls, "watch-countdown": countdown,
         "iphone-live": live, "iphone-indoor": detail}
with sync_playwright() as p:
    b = p.chromium.launch()
    for name, html in shots.items():
        pg = b.new_page(device_scale_factor=2, viewport={"width": 440 if name.startswith("iphone") else 300, "height": 900 if name.startswith("iphone") else 350})
        pg.set_content(html)
        el = pg.locator("body > div").first
        el.screenshot(path=f"shots/{name}.png", omit_background=True)
    b.close()
print("done")
