#!/usr/bin/env python3
"""Capture real DEBUG views with original demo art, then validate RGB store PNGs."""
import argparse, base64, hashlib, html, json, os, shutil, signal, struct, subprocess, tempfile, time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / 'build/release-materials/screenshots'
LANGUAGES = {'en-US':'en', 'pt-BR':'pt-BR', 'es-ES':'es', 'de-DE':'de', 'fr-FR':'fr', 'it':'it'}
SCENES = {
    'iPhone':['home','search','player','queue','downloads','equalizer'],
    'iPad':['home','search','player','queue','downloads','equalizer'],
    'TV':['home','library','search','player','queue','equalizer'],
    'Mac':['home','albums','search','artists','queue','equalizer'],
}
SIZES = {'iPhone':(1206,2622), 'iPad':(2064,2752), 'TV':(1920,1080), 'Mac':(1280,800)}

def run(args, **kwargs):
    return subprocess.run(args, check=True, timeout=kwargs.pop('timeout',90), capture_output=True, **kwargs)

def rgb(source, target):
    target.parent.mkdir(parents=True,exist_ok=True)
    run(['ffmpeg','-y','-i',str(source),'-vf','format=rgb24','-frames:v','1','-update','1',str(target)])

def import_mac(source, output):
    # CUA supplies native window bytes, which may be JPEG even when a caller used a .png filename.
    for locale in LANGUAGES:
        for index,scene in enumerate(SCENES['Mac'],1):
            name=f'{index:02d}-{scene}'
            inputs=[p for ext in ['.png','.jpg','.jpeg'] if (p:=source/locale/(name+ext)).exists()]
            if len(inputs)!=1:raise ValueError(f'Expected one native capture for {locale}/{name}')
            dimensions=run(['magick','identify','-format','%w %h',str(inputs[0])],text=True).stdout
            if dimensions!='1280 800':raise ValueError(f'Incorrect native window size: {inputs[0]}: {dimensions}')
            target=output/'Mac'/locale/(name+'.png');target.parent.mkdir(parents=True,exist_ok=True)
            run(['magick',str(inputs[0]),'-background','#0d100e','-alpha','remove','-alpha','off',
                 '-depth','8','-define','png:color-type=2',str(target)])
    print('Imported 30 native CUA window captures without resizing or changing the UI.',flush=True)

def present_mac(products, output, identity, locale, scene):
    # Presentation of this project's own silent developer fixture. Native screenshots are taken only through CUA.
    pidfile=output.parent/'mac-capture-pid.json'
    if pidfile.exists():
        pid=json.loads(pidfile.read_text())['pid']
        command=subprocess.run(['ps','-p',str(pid),'-o','command='],capture_output=True,text=True,timeout=5).stdout
        if '--store-capture' in command and '/capture-app/Ephyrio.app/' in command:os.kill(pid,signal.SIGTERM)
    app=output.parent/'capture-app/Ephyrio.app'
    if not app.exists():
        shutil.copytree(products/'Debug/Ephyrio.app',app)
        shutil.copytree(ROOT/'docs/release/media/covers',app/'Contents/Resources/StoreCovers')
        run(['codesign','--force','--deep','--sign',identity,'--preserve-metadata=entitlements',str(app)])
    with (output.parent/'mac-capture.log').open('wb') as log:
        process=subprocess.Popen([str(app/'Contents/MacOS/Ephyrio'),'--ui-testing-mac','--store-capture',
            '--store-scene',scene,'--app-language',LANGUAGES[locale]],stdout=log,stderr=log,start_new_session=True)
    pidfile.write_text(json.dumps({'pid':process.pid}))
    print('Presented silent Mac fixture:',locale,scene,'PID',process.pid,flush=True)

def capture_mac(products, output, identity):
    app = output.parent / 'capture-app/Ephyrio.app'
    if app.exists():
        shutil.rmtree(app)
    shutil.copytree(products / 'Debug/Ephyrio.app', app)
    shutil.copytree(ROOT / 'docs/release/media/covers', app / 'Contents/Resources/StoreCovers', dirs_exist_ok=True)
    run(['codesign', '--force', '--deep', '--sign', identity, '--preserve-metadata=entitlements', str(app)])
    with tempfile.TemporaryDirectory(prefix='ephyrio-mac-shot-') as folder:
        for locale, language in LANGUAGES.items():
            for index, scene in enumerate(SCENES['Mac'], 1):
                raw = Path(folder) / f'{locale}-{index:02d}-{scene}.png'
                target = output / 'Mac' / locale / f'{index:02d}-{scene}.png'
                target.parent.mkdir(parents=True, exist_ok=True)
                res = run([
                    str(app / 'Contents/MacOS/Ephyrio'),
                    '--ui-testing-mac', '--store-capture',
                    '--store-scene', scene,
                    '--app-language', language,
                    '-AppleLanguages', f'({language})',
                    '--store-output', '-',
                ], timeout=30, text=True)
                b64 = None
                for line in res.stdout.splitlines():
                    if line.startswith('EPHYRIO_PNG_B64:'):
                        b64 = line.split(':', 1)[1].strip()
                        break
                if not b64:
                    raise RuntimeError(f'Missing Mac capture stdout payload: {locale}/{scene}')
                raw.write_bytes(base64.b64decode(b64))
                run([
                    'magick', str(raw),
                    '-resize', '1280x800!',
                    '-background', '#0d100e', '-alpha', 'remove', '-alpha', 'off',
                    '-colorspace', 'sRGB', '-depth', '8', '-define', 'png:color-type=2',
                    str(target),
                ])
                print('Mac', locale, scene, flush=True)


def capture_simulator(udid, family, scene, language, target):
    args=['--ui-testing-tv' if family=='TV' else '--ui-testing-shell', '--store-capture',
          '--store-scene',scene,'--app-language',language,'-AppleLanguages',f'({language})']
    if family!='TV' and scene in ['search','downloads']:args+=['--start-tab',scene]
    if scene=='downloads':args+=['--downloads-ready']
    run(['xcrun','simctl','launch','--terminate-running-process',udid,'com.gigliodev.ephyrio']+args)
    with tempfile.TemporaryDirectory(prefix='ephyrio-shot-') as folder:
        raw=Path(folder)/'raw.png';previous=None;stable=0;activated=False;start=time.monotonic()
        while time.monotonic()-start<35:
            run(['xcrun','simctl','io',udid,'screenshot',str(raw)])
            current=hashlib.sha256(raw.read_bytes()).digest()
            stable=stable+1 if current==previous else 0;previous=current
            if stable>=2 and time.monotonic()-start>1.5:
                text=' '.join(json.loads(run([str(ROOT/'build/release-materials/recognize-capture'),str(raw)],text=True).stdout)).casefold()
                if scene=='library':
                    expected={'en':'albums','pt-BR':'álbuns','es':'álbumes','de':'alben','fr':'albums','it':'album'}[language]
                elif scene=='equalizer':
                    expected='16k'
                else:expected='low tide'
                if expected in text:
                    rgb(raw,target);return
                if family=='TV' and not activated:
                    run(['xcrun','simctl','launch',udid,'com.gigliodev.ephyrio'])
                    activated=True;previous=None;stable=0
            time.sleep(.25)  # Throttle bounded screenshot polling, not a fixed result wait.
        raise RuntimeError(f'No stable capture: {family}/{language}/{scene}')

def validate(output, families):
    records=[]
    for family in families:
        for locale in LANGUAGES:
            hashes=set()
            for index,scene in enumerate(SCENES[family],1):
                p=output/family/locale/f'{index:02d}-{scene}.png';data=p.read_bytes()
                if data[:8]!=b'\x89PNG\r\n\x1a\n':raise ValueError(f'Not PNG: {p}')
                width,height,depth,color=struct.unpack('>IIBB',data[16:26])
                if (width,height)!=SIZES[family] or depth!=8 or color!=2:
                    raise ValueError(f'Incorrect size/RGB format: {p}: {width}x{height}/{depth}/{color}')
                digest=hashlib.sha256(data).hexdigest()
                if digest in hashes:raise ValueError(f'Duplicate scene: {p}')
                hashes.add(digest)
                records.append({'path':p.relative_to(output).as_posix(),'size':[width,height],
                                'bytes':len(data),'sha256':digest,'source':'native simulator screen' if family!='Mac' else 'native window capture through CUA'})
    (output/'manifest.json').write_text(json.dumps({'capture':'Local silent DEBUG fixture; real production views; original demo art; no server/account data',
        'files':records},indent=2)+'\n')
    cards=''.join(f'<a href="{html.escape(r["path"])}"><img loading="lazy" src="{html.escape(r["path"])}"><span>{html.escape(r["path"])}</span></a>' for r in records)
    (output/'index.html').write_text('<!doctype html><meta charset="utf-8"><title>Ephyrio store captures</title>'
        '<style>body{background:#0d100e;color:#f3f5f3;font:16px system-ui;margin:32px}main{display:grid;grid-template-columns:repeat(auto-fit,minmax(260px,1fr));gap:24px}a{color:inherit;text-decoration:none;background:#1c211e;padding:12px;border-radius:16px}img{width:100%;height:320px;object-fit:contain}span{display:block;margin-top:12px}</style>'
        '<h1>Ephyrio — store captures</h1><p>Actual native views with fictional demo content. Select an image for full resolution.</p><main>'+cards+'</main>')
    print('Validated',len(records),'RGB screenshots.',flush=True)

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--products',type=Path,help='Xcode Build/Products directory')
    p.add_argument('--devices',type=Path,default=ROOT/'build/release-materials/capture-devices.json')
    p.add_argument('--output',type=Path,default=OUTPUT)
    p.add_argument('--families',nargs='+',choices=SCENES,help='Defaults to all families for verification, simulator families for capture')
    p.add_argument('--mac-sign-identity',default='Apple Development',help='Existing development identity for the disposable capture copy')
    p.add_argument('--present-mac',action='store_true',help='Present one Mac scene for a native CUA window capture')
    p.add_argument('--import-mac',type=Path,help='Import thirty already-captured CUA windows as opaque native-size PNGs')
    p.add_argument('--locale',choices=LANGUAGES,default='en-US')
    p.add_argument('--scene',choices=SCENES['Mac'],default='home')
    p.add_argument('--verify',action='store_true');a=p.parse_args()
    if a.import_mac:
        import_mac(a.import_mac,a.output);validate(a.output,list(SCENES));return
    if a.verify:validate(a.output,a.families or list(SCENES));return
    if not a.products:p.error('--products is required for capturing')
    if a.present_mac:
        present_mac(a.products,a.output,a.mac_sign_identity,a.locale,a.scene);return
    ocr=ROOT/'build/release-materials/recognize-capture'
    run(['swiftc',str(ROOT/'scripts/recognize-capture.swift'),'-o',str(ocr)])
    devices=json.loads(a.devices.read_text())
    families=a.families or ['iPhone','iPad','TV']
    for family in families:
        if family=='Mac':
            capture_mac(a.products, a.output, a.mac_sign_identity)
            continue
        else:
            udid=devices[family]
            run(['xcrun','simctl','bootstatus',udid,'-b'], timeout=120)
            app=a.products/('Debug-appletvsimulator' if family=='TV' else 'Debug-iphonesimulator')/'Ephyrio.app'
            run(['xcrun','simctl','install',udid,str(app)])
            container=Path(run(['xcrun','simctl','get_app_container',udid,'com.gigliodev.ephyrio','data'],text=True).stdout.strip())
            shutil.copytree(ROOT/'docs/release/media/covers',container/'Library/Caches/StoreCovers',dirs_exist_ok=True)
            if family!='TV':
                audio=container/'Library/Caches/StoreAudio';audio.mkdir(parents=True,exist_ok=True)
                catalog=ROOT/'build/release-materials/demo-catalog'
                tracks=json.loads((catalog/'catalog.json').read_text())['tracks'][:3]
                for identifier,track in zip(['low-tide','glass-tides','harbor'],tracks):
                    source=catalog/track['path'];shutil.copyfile(source,audio/(identifier+source.suffix))
        for locale,language in LANGUAGES.items():
            for index,scene in enumerate(SCENES[family],1):
                target=a.output/family/locale/f'{index:02d}-{scene}.png'
                capture_simulator(udid,family,scene,language,target)
                print(family,locale,scene,flush=True)
        if family!='Mac':run(['xcrun','simctl','terminate',udid,'com.gigliodev.ephyrio'])
    validate(a.output,families)

if __name__=='__main__':main()
