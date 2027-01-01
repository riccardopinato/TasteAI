"""TasteAI exact current-main Android screenshot-only; no user data or account."""
import argparse, hashlib, json, os, re, struct, subprocess, time, unittest, zlib
import xml.etree.ElementTree as ET
from pathlib import Path
BASE="4c01e1c6e6e15c93b1b8908fa480137770c60efb"
BRANCH="refs/heads/ci/tasteai-screenshots-20270101"
PATHS={".github/workflows/tasteai-screenshots.yml","scripts/tasteai_screenshots.py"}
PKG="com.riccardopinato.tasteai"
SIZE=(1080,1920)
QUERY="Tempura di Foglie di Salvia e Gambi di Sedano"
SHOTS=["01-catalogo.png","02-filtri.png","03-ispirami.png","04-anti-spreco.png"]
ERRORS=("Impossibile caricare il catalogo locale","Caricamento ricette","Impossibile salvare i preferiti","Google Sign-In non è configurato","Gli acquisti Premium non sono configurati","Toast","Test ad","Sblocca TasteAI Plus","Indirizzo email","Riprova")
def require(value,msg):
    if not value: raise RuntimeError(msg)
def run(*a,timeout=30,check=True):
    return subprocess.run(a,capture_output=True,timeout=timeout,check=check)
def git(*a): return run("git",*a).stdout.decode().strip()
def sha(b): return hashlib.sha256(b).hexdigest()
def norm(s): return " ".join(s.split()).casefold()
def scope():
    e=os.environ
    source=e.get("GITHUB_SHA","")
    require(e.get("GITHUB_REPOSITORY")=="riccardopinato/TasteAI"
            and e.get("GITHUB_EVENT_NAME")=="push" and e.get("GITHUB_REF")==BRANCH
            and re.fullmatch(r"[a-f0-9]{40}",source) and git("rev-parse","HEAD")==source,
            "exact branch/head/event required")
    require(git("rev-parse","HEAD^")==BASE and len(git("rev-list","--parents","-n","1","HEAD").split())==2,
            "exact one-parent main baseline required")
    require(set(git("diff","--name-only",BASE,source).splitlines())==PATHS,
            "additional paths forbidden")
    require(set(git("diff","--name-status",BASE,source).splitlines())=={"A\t"+p for p in PATHS},
            "only new screenshot-only files allowed")
    for path in sorted(PATHS):
        entry=git("ls-tree",source,"--",path)
        require(re.fullmatch(r"100644 blob [a-f0-9]{40}\t"+re.escape(path),entry),
                "only regular non-executable source files admitted")
def nodes(xml):
    result=[]
    for n in ET.fromstring(xml).iter("node"):
        if n.get("package")!=PKG or n.get("visible-to-user")=="false": continue
        coords=list(map(int,re.findall(r"-?\d+",n.get("bounds",""))))
        if len(coords)!=4: continue
        l,t,r,b=coords
        l,t,r,b=max(l,0),max(t,0),min(r,SIZE[0]),min(b,SIZE[1])
        if l>=r or t>=b: continue
        a={norm(v) for key in ("text","content-desc") for v in n.get(key,"").splitlines() if v.strip()}
        checked={"true":True,"false":False}.get(n.get("checked")) if n.get("checkable")=="true" else None
        result.append((a,((l+r)//2,(t+b)//2),n.get("clickable")=="true" and n.get("enabled")!="false",checked))
    return result
def labels(n): return set().union(*(row[0] for row in n))
def seen(n,s,partial=False):
    return any(norm(s) in v for v in labels(n)) if partial else norm(s) in labels(n)
def point(n,s):
    p={pt for text,pt,active,_ in n if active and norm(s) in text}
    return next(iter(p)) if len(p)==1 else None
def clean(n):
    return bool(labels(n)) and not any(seen(n,e,True) for e in ERRORS) and not any(re.search(r"[^\s@]+@[^\s@]+\.[^\s@]+",x) for x in labels(n))
def nav(n):
    return clean(n) and all(seen(n,x) for x in ("TasteAI","Cerca","Anti-spreco","Preferiti","Profilo","Ispirami"))
def positive_result(n):
    return any(re.search(r"\brisultati:\s*1\b",x) for x in labels(n))
def catalog(n):
    return nav(n) and positive_result(n) and seen(n,"Filtri") and seen(n,"Aggiungi ai preferiti",True) and seen(n,QUERY,True) and not seen(n,"Premium")
def filters(n):
    return nav(n) and positive_result(n) and not seen(n,"Premium") and all(seen(n,s) for s in ("Filtri","Difficoltà","Tempo massimo","Solo anti-spreco","Azzera filtri"))
def inspire(n):
    return nav(n) and all(seen(n,s) for s in ("Non sai cosa cucinare?","Categoria","Difficoltà","Solo anti-spreco"))
def anti(n):
    return nav(n) and all(seen(n,s) for s in ("Cucina quello che hai già","Trova ricette anti-spreco"))
def validate_png(raw):
    require(raw.startswith(b"\x89PNG\r\n\x1a\n") and 45<=len(raw)<=8*1024*1024,
            "PNG size/signature rejected")
    pos=8; bpp=None; ended=False; phase="header"; anc=set(); compressed=bytearray()
    allowed={b"sRGB": lambda b: len(b)==1 and b[0]<=3,
             b"gAMA": lambda b:b==struct.pack(">I",45455),
             b"cHRM": lambda b:b==struct.pack(">8I",31270,32900,64000,33000,30000,60000,15000,6000)}
    while pos<len(raw):
        require(pos+12<=len(raw),"truncated PNG chunk")
        length=struct.unpack_from(">I",raw,pos)[0];end=pos+12+length
        require(end<=len(raw),"truncated PNG payload")
        name=raw[pos+4:pos+8];payload=raw[pos+8:end-4]
        require(zlib.crc32(name+payload)&0xffffffff==struct.unpack_from(">I",raw,end-4)[0],"PNG CRC")
        if name==b"IHDR":
            require(phase=="header" and length==13,"invalid PNG header ordering")
            w,h,depth,typ,comp,filt,interlace=struct.unpack(">IIBBBBB",payload)
            require((w,h)==SIZE and depth==8 and typ in (2,6) and comp==filt==interlace==0,"unexpected PNG encoding")
            bpp=3 if typ==2 else 4;phase="ancillary"
        elif name in allowed:
            require(phase=="ancillary" and name not in anc and allowed[name](payload),
                    "unapproved or malformed PNG color metadata")
            anc.add(name)
        elif name==b"IDAT":
            require(phase in ("ancillary","data") and bpp is not None,"invalid PNG IDAT order")
            compressed.extend(payload);phase="data"
        elif name==b"IEND":
            require(phase=="data" and length==0 and end==len(raw),"PNG IEND or trailing bytes")
            ended=True;phase="end"
        else:
            raise RuntimeError("unapproved PNG chunk; possible private metadata")
        pos=end
    require(ended and bpp and compressed,"PNG payload missing")
    stride=SIZE[0]*bpp+1;expected=stride*SIZE[1];codec=zlib.decompressobj()
    decoded=codec.decompress(compressed,expected+1)
    require(codec.eof and not codec.unused_data and not codec.unconsumed_tail
        and len(decoded)==expected and all(decoded[i]<=4 for i in range(0,expected,stride)),
        "invalid PNG scanlines")
def offline_indicators(read):
    # Evaluate all independent predicates, never short-circuit. Only fixed
    # status tokens can leave this function; no raw dumps, addresses or logs.
    def safe(*command):
        try:return read(*command,timeout=8)
        except (subprocess.CalledProcessError,subprocess.TimeoutExpired):return None
    def setting(key,known):
        value=safe("settings","get","global",key)
        if value is None:return "command_failed"
        if value=="null":return "unset"
        return known.get(value,"unknown")
    wifi=safe("cmd","wifi","status")
    if wifi is None:wifi_service="command_failed"
    elif re.search(r"(?im)^\s*Wifi is disabled\s*$",wifi):wifi_service="disabled"
    elif re.search(r"(?im)^\s*Wifi is enabled\s*$",wifi):wifi_service="enabled"
    else:wifi_service="unknown"
    connectivity=safe("dumpsys","connectivity")
    if connectivity is None:default="command_failed"
    else:
        matches=re.findall(r"(?im)^[ \t]*Active default network:[ \t]*([^\r\n]*)",connectivity)
        if len(matches)==1:
            val=matches[0].strip().casefold()
            default="none" if val in ("none","null") else ("present" if val else "unknown")
        else:default="missing" if not matches else "ambiguous"
    return {"airplane":setting("airplane_mode_on",{"0":"off","1":"on"}),
            "wifi_setting":setting("wifi_on",{"0":"disabled","1":"enabled","2":"override","3":"airplane_disabled"}),
            "data_setting":setting("mobile_data",{"0":"disabled","1":"enabled"}),
            "wifi_service":wifi_service,"default_network":default}
def offline_ok(indicators):
    return indicators=={"airplane":"on","wifi_setting":"disabled","data_setting":"disabled",
                        "wifi_service":"disabled","default_network":"none"}

def installed_version(package_dump):
    # Package manager identity, independent of host APK's inspected badging.
    # Require one exact package record and unambiguous exact version fields.
    package_headers=re.findall(r"(?m)^\s*Package \[([^\]]+)\] \([^\n]+\):\s*$",package_dump)
    codes=re.findall(r"(?m)^\s*versionCode=(\S+)(?:\s+[^\n]*)?$",package_dump)
    names=re.findall(r"(?m)^\s*versionName=(\S+)\s*$",package_dump)
    return package_headers==[PKG] and codes==["14"] and names==["0.13.0"]

def capture(preflight_only=False):
    scope()
    print("STAGE identity",flush=True)
    serial=run("adb","get-serialno").stdout.decode().strip()
    require(re.fullmatch(r"emulator-\d+",serial),"not emulator")
    def adb(*a,timeout=30,check=True): return run("adb","-s",serial,*a,timeout=timeout,check=check)
    def shell(*a,timeout=30): return adb("shell",*a,timeout=timeout).stdout.decode(errors="replace").strip()
    require(shell("getprop","ro.kernel.qemu")=="1" or shell("getprop","ro.boot.qemu")=="1","not disposable QEMU")
    def emulator_identity():
        return ((shell("getprop","ro.kernel.qemu")=="1" or shell("getprop","ro.boot.qemu")=="1")
                and shell("getprop","ro.build.version.sdk")=="35"
                and shell("getprop","ro.product.cpu.abi")=="x86_64"
                and run("adb","get-serialno").stdout.decode().strip()==serial)
    require(emulator_identity(),"unexpected SDK/ABI/emulator identity")
    require(f"package:{PKG}" not in shell("pm","list","packages",PKG).splitlines(),"installed app already exists")
    if preflight_only:
        for name,cmd in (("airplane",("cmd","connectivity","airplane-mode","enable")),
                         ("wifi",("svc","wifi","disable")),("data",("svc","data","disable"))):
            print("STAGE pre_install_disable_"+name,flush=True)
            shell(*cmd)
    last_offline=None
    def offline_snapshot(stage):
        nonlocal last_offline
        indicators=offline_indicators(shell)
        good=offline_ok(indicators)
        if not good or indicators!=last_offline:
            print("TASTE_OFFLINE_DIAGNOSTIC",json.dumps({"stage":stage,"passed":good,"states":indicators},
                sort_keys=True),flush=True)
        last_offline=indicators
        return good
    def initial_offline():
        for attempt in range(1,21):
            if offline_snapshot("pre_install_initial_"+str(attempt)):
                time.sleep(1)
                if offline_snapshot("pre_install_stable_"+str(attempt)):return
            time.sleep(1)
        raise RuntimeError("initial stable offline boundary not verified")
    def network_guard():
        # No reassertion or recovery after app installation. Any transition
        # terminates the capture, with no artifact uploaded.
        require(offline_snapshot("guard_first"),"offline boundary lost")
        time.sleep(1)
        require(offline_snapshot("guard_second"),"offline boundary not stable")
    print("STAGE offline",flush=True)
    initial_offline()
    if preflight_only:
        print("TASTE_OFFLINE_PREFLIGHT_PASS",flush=True)
        return
    # The same emulator remains active throughout the action script; the
    # second stage does not reassert any network state after the host build.
    print("STAGE ephemeral_apk_identity",flush=True)
    apk=Path("build/app/outputs/flutter-apk/app-debug.apk")
    require(apk.is_file(),"missing ephemeral debug APK")
    sdk=Path(os.environ["ANDROID_HOME"])
    aapt=sorted(sdk.glob("build-tools/*/aapt"), key=lambda x:tuple(map(int,re.findall(r"\d+",x.parent.name))))[-1]
    badging=run(str(aapt),"dump","badging",str(apk)).stdout.decode()
    require(re.search(r"(?m)^package: name='com.riccardopinato.tasteai' versionCode='14' versionName='0.13.0'",badging)
        and "application-debuggable" in badging and re.search(r"(?m)^native-code:.*'x86_64'",badging),
        "unexpected debug identity")
    signer=run(str(aapt.with_name("apksigner")),"verify","--print-certs",str(apk)).stdout.decode()
    require("CN=Android Debug" in signer and signer.count("certificate SHA-256 digest:")==1,"not sole debug signer")
    shell("wm","size","1080x1920");shell("wm","density","360")
    shell("settings","put","system","font_scale","1.0")
    shell("settings","put","system","accelerometer_rotation","0")
    shell("settings","put","system","user_rotation","0")
    def display_guard():
        require(bool(re.search(r"(?m)^Override size: 1080x1920\s*$",shell("wm","size")))
            and bool(re.search(r"(?m)^Override density: 360\s*$",shell("wm","density")))
            and float(shell("settings","get","system","font_scale"))==1.0
            and shell("settings","get","system","accelerometer_rotation")=="0"
            and shell("settings","get","system","user_rotation")=="0","wrong display")
    print("STAGE display",flush=True)
    display_guard()
    shell("input","keyevent","KEYCODE_WAKEUP");shell("wm","dismiss-keyguard")
    network_guard();require(emulator_identity(),"emulator changed before install")
    print("STAGE install",flush=True)
    install=adb("install",str(apk),timeout=180)
    require(install.stdout.decode().splitlines()[-1:] == ["Success"],"install success absent")
    network_guard();require(emulator_identity(),"emulator changed after install")
    require(installed_version(shell("dumpsys","package",PKG)),"installed package/version identity mismatch")
    network_guard()
    print("STAGE locale",flush=True)
    shell("cmd","locale","set-app-locales",PKG,"--user","0","--locales","it")
    require("[it]" in shell("cmd","locale","get-app-locales",PKG,"--user","0"),"Italian app locale not admitted")
    network_guard();display_guard()
    print("STAGE startup",flush=True)
    shell("am","start","-W","-a","android.intent.action.MAIN","-c","android.intent.category.LAUNCHER","-n",PKG+"/.MainActivity",timeout=90)
    network_guard();display_guard()
    pid=shell("pidof",PKG);require(pid.isdigit(),"unique process absent")
    def front():
        windows=shell("dumpsys","window","windows")
        matches=re.findall(r"(?m)^\s*mCurrentFocus=Window\{[^\n]*?\bu\d+\s+([^/\s}]+)/([^\s}]+)\}",windows)
        return shell("pidof",PKG)==pid and len(matches)==1 and matches[0] in ((PKG,".MainActivity"),(PKG,PKG+".MainActivity"))
    def fresh():
        if not front(): return None
        p=f"/data/local/tmp/gallery-shot-{time.monotonic_ns()}.xml"
        try:
            r=adb("shell","uiautomator","dump",p,check=False,timeout=18)
            if r.returncode or not re.search(rb"dumped to:\s*"+re.escape(p.encode())+rb"(?=\s|$)",r.stdout+r.stderr):return None
            xml=adb("exec-out","cat",p,check=False)
            if xml.returncode or not xml.stdout or not front():return None
            return nodes(xml.stdout)
        except (ET.ParseError,subprocess.TimeoutExpired):return None
        finally: adb("shell","rm","-f",p,check=False)
    def wait(stage,predicate):
        until=time.monotonic()+80; samples=0
        while time.monotonic()<until:
            n=fresh()
            if n:
                samples+=1
                if predicate(n):return n
            time.sleep(1)
        print("TASTE_DIAGNOSTIC",json.dumps({"stage":stage,"fresh_samples":samples,"front":front()}),flush=True)
        raise RuntimeError("required UI state absent: "+stage)
    def tap(name):
        n=wait("target:"+name,lambda x:point(x,name) is not None)
        x,y=point(n,name);shell("input","tap",str(x),str(y))
    shots={}
    def shot(name,stage,predicate):
        print("STAGE capture "+stage,flush=True)
        until=time.monotonic()+40
        while time.monotonic()<until:
            network_guard();display_guard();require(emulator_identity(),"emulator changed")
            before=wait(stage,predicate)
            network_guard()
            raw=adb("exec-out","screencap","-p").stdout;validate_png(raw)
            after=fresh()
            network_guard();display_guard();require(emulator_identity(),"emulator changed")
            if after and predicate(after) and labels(before)==labels(after):
                shots[name]=raw;return
            time.sleep(1)
        raise RuntimeError("visible fixture pixels/UI not verified: "+stage)
    # Query the exact free, ready, text-only catalog entry. Its Italian summary
    # is empty on exact source, so no nutrition claim or other content is shown.
    # Require exactly one actual result, never use broad recipe content.
    n=wait("initial catalog loaded",lambda n:nav(n) and seen(n,"Filtri"))
    target=point(n,"Cerca ricette, ingredienti o tecniche…")
    require(target is not None,"search field uniquely visible")
    shell("input","tap",str(target[0]),str(target[1]))
    shell("input","text",QUERY.replace(" ","%s"))
    shell("input","keyevent","KEYCODE_BACK")
    shot(SHOTS[0],"catalog",catalog)
    tap("Filtri")
    shot(SHOTS[1],"filters",filters)
    # Ispirami label appears on bottom nav; no other Ispirami on catalog.
    tap("Ispirami")
    shot(SHOTS[2],"inspire",inspire)
    # Input form, no synthetic suggestion or claims, no recipe content or account.
    tap("Anti-spreco")
    shot(SHOTS[3],"anti-waste",anti)
    network_guard();display_guard();require(emulator_identity(),"emulator changed before artifact")
    require(set(shots)==set(SHOTS) and len({sha(b) for b in shots.values()})==4,"final evidence mismatch")
    out=Path("build/tasteai-screenshots");require(not out.exists(),"stale output")
    out.mkdir(parents=True)
    for name in SHOTS:(out/name).write_bytes(shots[name])
    require(set(p.name for p in out.iterdir())==set(SHOTS),"artifact allowlist")
    print("TASTE_SCREENSHOT_EVIDENCE",json.dumps({"source":os.environ["GITHUB_SHA"],"run":os.environ["GITHUB_RUN_ID"],
          "screenshots":[{"file":n,"sha256":sha(shots[n]),"width":SIZE[0],"height":SIZE[1]} for n in SHOTS],
          "visual_review":"NOT_VERIFIED","store_ready":False}))
class Tests(unittest.TestCase):
    def ns(self,*labels):return [(set(map(norm,labels)),(i+1,2),True,None) for i in [0]]
    def test_routes(self):
        n=self.ns("TasteAI","Cerca","Anti-spreco","Preferiti","Profilo","Ispirami")
        c=n+self.ns("Filtri","Risultati: 1","Aggiungi ai preferiti",QUERY)
        f=n+self.ns("Filtri","Risultati: 1","Difficoltà","Tempo massimo","Solo anti-spreco","Azzera filtri")
        i=n+self.ns("Non sai cosa cucinare?","Categoria","Difficoltà","Solo anti-spreco")
        a=n+self.ns("Cucina quello che hai già","Trova ricette anti-spreco")
        for p,x in ((catalog,c),(filters,f),(inspire,i),(anti,a)):
            self.assertTrue(p(x))
            self.assertFalse(p(n))
            self.assertFalse(p(x+self.ns("Riprova")))
            self.assertFalse(p(x+self.ns("abc@example.com")))
        self.assertFalse(catalog(n+self.ns("Filtri","Risultati: 0","Aggiungi ai preferiti",QUERY)))
        self.assertFalse(catalog(c+self.ns("Premium")))
        self.assertFalse(catalog(n+self.ns("Filtri","Risultati: 2","Aggiungi ai preferiti",QUERY)))
    def test_offline_diagnostics(self):
        values={("settings","get","global","airplane_mode_on"):"1",
                ("settings","get","global","wifi_on"):"0",
                ("settings","get","global","mobile_data"):"0",
                ("cmd","wifi","status"):"Wifi is disabled",
                ("dumpsys","connectivity"):"  Active default network: none\n"}
        def read(*args,timeout):
            if values[args] is None:raise subprocess.TimeoutExpired(args,timeout)
            return values[args]
        self.assertTrue(offline_ok(offline_indicators(read)))
        for key,bad,field,want in (
            (("settings","get","global","airplane_mode_on"),"0","airplane","off"),
            (("settings","get","global","wifi_on"),"3","wifi_setting","airplane_disabled"),
            (("settings","get","global","wifi_on"),"2","wifi_setting","override"),
            (("settings","get","global","mobile_data"),"null","data_setting","unset"),
            (("settings","get","global","mobile_data"),"1","data_setting","enabled"),
            (("cmd","wifi","status"),"Wifi is enabled","wifi_service","enabled"),
            (("cmd","wifi","status"),None,"wifi_service","command_failed"),
            (("dumpsys","connectivity"),"Active default network: sensitive_address","default_network","present"),
            (("dumpsys","connectivity"),"unknown dump containing sensitive_address","default_network","missing"),
            (("dumpsys","connectivity"),"Active default network: none\nActive default network: 19","default_network","ambiguous"),
        ):
            before=values[key];values[key]=bad
            actual=offline_indicators(read)
            self.assertEqual(actual[field],want)
            self.assertFalse(offline_ok(actual))
            self.assertNotIn("sensitive_address",str(actual))
            values[key]=before
    def test_installed_version(self):
        sample=f"Packages:\n  Package [{PKG}] (123ab):\n    versionCode=14 minSdk=23 targetSdk=36\n    versionName=0.13.0\n"
        self.assertTrue(installed_version(sample))
        for bad in (sample.replace("versionCode=14","versionCode=141"),
                    sample.replace("versionName=0.13.0","versionName=0.13.0-dev"),
                    sample.replace(PKG,PKG+".qa"),
                    sample+"    versionCode=14 minSdk=23 targetSdk=36\n",
                    sample+"    versionName=0.13.0\n",
                    sample+f"  Package [{PKG}] (456cd):\n"):
            self.assertFalse(installed_version(bad))
    def test_strict_png(self):
        def chunk(name,payload):
            return struct.pack(">I",len(payload))+name+payload+struct.pack(">I",zlib.crc32(name+payload)&0xffffffff)
        sig=b"\x89PNG\r\n\x1a\n"
        header=chunk(b"IHDR",struct.pack(">IIBBBBB",*SIZE,8,2,0,0,0))
        data=chunk(b"IDAT",zlib.compress(bytes((SIZE[0]*3+1)*SIZE[1])))
        end=chunk(b"IEND",b"")
        validate_png(sig+header+chunk(b"sRGB",b"\x00")+data+end)
        for meta in (chunk(b"tEXt",b"secret\x00private"),chunk(b"iTXt",b"private"),
                     chunk(b"eXIf",b"private"),chunk(b"iCCP",b"profile"),chunk(b"sRGB",b"\x04"),
                     chunk(b"sRGB",b"\x00")*2):
            with self.assertRaises(RuntimeError):validate_png(sig+header+meta+data+end)
        with self.assertRaises(RuntimeError):validate_png(sig+header+data+end+b"trailing")
if __name__=="__main__":
    p=argparse.ArgumentParser();g=p.add_mutually_exclusive_group(required=True)
    g.add_argument("--scope",action="store_true");g.add_argument("--capture",action="store_true");g.add_argument("--preflight",action="store_true");g.add_argument("--self-test",action="store_true")
    a=p.parse_args()
    if a.scope:scope()
    elif a.capture:capture()
    elif a.preflight:capture(preflight_only=True)
    else:unittest.main(argv=[__file__])
