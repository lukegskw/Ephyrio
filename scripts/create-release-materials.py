#!/usr/bin/env python3
"""Export editable store copy and original, accurately labelled promotional graphics."""
import argparse, base64, hashlib, html, json, struct, subprocess, sys, textwrap, zipfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
COPY={
 'en-US':('Your music, within reach','Music from your own server.'),
 'pt-BR':('Sua música sempre por perto','Música do seu servidor.'),
 'es-ES':('Tu música, siempre a mano','Música de tu propio servidor.'),
 'de-DE':('Deine Musik, direkt zur Hand','Musik vom eigenen Server.'),
 'fr-FR':('Votre musique à portée de main','Musique de votre serveur.'),
 'it':('La tua musica a portata di mano','Musica dal tuo server.'),
}

def put(path,text):path.parent.mkdir(parents=True,exist_ok=True);path.write_text(text+'\n')
def data_url(path):return 'data:image/png;base64,'+base64.b64encode(path.read_bytes()).decode()

def metadata(source, output):
 data=json.loads(source.read_text());default_name=data['current_display_name']
 assert len(default_name)<=30
 exported=0
 for platform in ['iOS','macOS','tvOS']:
  for locale,values in data['localizations'].items():
   name=values.get('name',default_name)
   description=values['description_common']+'\n\n'+values['platform_details'][platform]
   assert len(name)<=30, f'{locale} name too long: {len(name)}'
   assert len(values['subtitle'])<=30, f'{locale} subtitle too long: {len(values["subtitle"])}'
   assert len(values['promotional_text'])<=170, f'{locale} promotional_text too long: {len(values["promotional_text"])}'
   assert len(values['keywords'])<=100 and len(values['keywords'].encode())<=100, f'{locale} keywords too long'
   assert len(description)<=4000, f'{locale} description too long: {len(description)}'
   fields={'name':name,'subtitle':values['subtitle'],'description':description,
     'promotional_text':values['promotional_text'],'keywords':values['keywords'],
     'support_url':data['support_url'],'privacy_url':data['privacy_policy_url']}
   for field,value in fields.items():put(output/platform/locale/(field+'.txt'),value)
   exported+=1
 locale_count=len(data['localizations'])
 put(output/'README.txt',f'''Ephyrio {data.get('version','1.0')} — editable App Store Connect copy

Folders contain plain-text fields for manual entry, not an API upload payload.
One app record, three platform versions; CarPlay belongs to iOS. Six app UI languages
(en-US, pt-BR, es-ES, de-DE, fr-FR, it) plus three store-only ASO localizations
(en-GB, es-MX, no) are provided ({locale_count} locales x 3 platforms = {exported} sets).
App category: Music. Initial price: Free.
Descriptions name only shipped features; downloads are described only in the iOS version.
Name/subtitle/promotion/description/UTF-8 keyword limits are validated by the exporter.

Owner decisions still required in App Store Connect: legal copyright owner, private App Review
contact, feedback contact for TestFlight, territories, trader/account declarations, content rights,
age rating and the final App Privacy assessment. No values for these are guessed here.
The public Marketing URL can be omitted; the chosen Support and Privacy URLs are included.
Review credentials and the real demo endpoint belong only in private App Review fields.
No store record, submission, pricing or account was modified by generating these files.''')
 put(output/'review-notes-template.txt','''Ephyrio is an independent Jellyfin music client, not a music subscription or hosting service.
Version 1.0 is free and contains no in-app purchases. It requires a user-supplied Jellyfin account.

Sign-in required: Yes. Supply the dedicated reviewer username/password in the private fields.
Demo server URL: ENTER ONLY IN THE PRIVATE APP REVIEW NOTES; no VPN is required.

On first launch enter the supplied demo server URL, continue and choose password sign-in.
Enter the review account credentials. Quick Connect is optional; it is not required for review.
Search Nova Reyes, open Glass Tides, and play Low Tide. The demo uses original instrumental
recordings and artwork with fictional artist metadata. It is separate from the developer's private library.
Home, Library, Search, Favorites, playlists and the queue are available on all three platforms.
On iPhone/iPad, use a track/album/playlist menu to download, then open Downloads for offline playback.
CarPlay is included in the iOS app. Voice playback uses Siri media intents and the user's server library.
Mac and Apple TV cache metadata/artwork and stream audio; they do not provide audio downloads.
The app does not create accounts or sell digital content. Sign-out removes its stored authentication.

HTTP support is retained for local, user-entered Jellyfin servers; onboarding warns before unencrypted use.
The supplied review endpoint uses HTTPS. The demo backend will remain active throughout review.

Before submission, verify every instruction against the actual TestFlight build and populate the private
server/account/contact fields. This template contains no working login or private endpoint.''')
 put(output/'testflight-what-to-test.txt','''Connect to the dedicated public demo server using password sign-in, with VPN disabled.
Confirm Home shows four albums, search Nova Reyes and play Low Tide; pause/resume, seek and skip.
Favorite/unfavorite a song and verify the change in Jellyfin and another signed-in device.
Create/edit a playlist and reorder the playback queue. Relaunch and resume the paused queue.
On iPhone/iPad download Glass Tides, enable airplane mode and play from Downloads; remove it afterwards.
On real CarPlay verify Library A–Z, limited/unlimited lists, Search restrictions and Siri artist playback.
On Mac check keyboard/media controls, drag-and-drop and closing/reopening the window during playback.
On Apple TV check remote focus, Settings return to tabs, seek, queue and account sign-out.
On each device verify system language, manual override, relaunch persistence, Support, Privacy and Licenses.
Do not use a private personal library when attaching public screenshots or feedback.''')
 print('Exported',exported,'localized platform copy sets.',flush=True)

def graphics(output, screenshots):
 import os, tempfile
 from concurrent.futures import ThreadPoolExecutor
 chrome='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
 logo=ROOT/'docs/design/logo/ephyrio-mark.svg'
 mark='data:image/svg+xml;base64,'+base64.b64encode(logo.read_bytes()).decode()
 jobs=[];cards=[]
 for locale,(headline,subtitle) in COPY.items():
  shot=data_url(screenshots/'iPhone'/locale/'03-player.png')
  for width,height in [(1920,1080),(1080,1080)]:
   square=width==height
   size='square' if square else 'landscape';path=output/locale/size
   uid=f'soc-{locale}-{size}'
   # Keep clean editable SVG source alongside the high-craft Chrome-rendered PNG
   lines=textwrap.wrap(headline,24 if square else 30)
   title=''.join(f'<tspan x="80" dy="{0 if i==0 else 76}">{html.escape(s)}</tspan>' for i,s in enumerate(lines))
   art_x=690 if square else 1435;art_y=350 if square else 150;art_w=300 if square else 365
   svg=f'''<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">
<defs><linearGradient id="bg-{uid}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#102a20"/><stop offset="0.5" stop-color="#0b1f17"/><stop offset="1" stop-color="#091410"/></linearGradient></defs>
<rect width="100%" height="100%" fill="url(#bg-{uid})"/>
<path d="M-30 {int(height*0.52)} C{int(width*0.26)} {int(height*0.42)} {int(width*0.54)} {int(height*0.60)} {int(width*0.82)} {int(height*0.49)} C{int(width*0.92)} {int(height*0.45)} {int(width*0.97)} {int(height*0.47)} {width+30} {int(height*0.50)} L{width+30} {height+30} L-30 {height+30} Z" fill="#143628" fill-opacity="0.72"/>
<path d="M-30 {int(height*0.72)} C{int(width*0.28)} {int(height*0.64)} {int(width*0.58)} {int(height*0.78)} {int(width*0.86)} {int(height*0.68)} L{width+30} {int(height*0.70)} L{width+30} {height+30} L-30 {height+30} Z" fill="#194432" fill-opacity="0.50"/>
<image href="{mark}" x="70" y="65" width="105" height="94"/>
<g fill="#f4f1e8" font-family="-apple-system,SF Pro Display,Helvetica,sans-serif">
<text x="195" y="138" font-size="68" font-weight="800">Ephyrio</text>
<text x="80" y="{285 if square else 375}" font-size="{60 if square else 76}" font-weight="800">{title}</text>
<text x="80" y="{470 if square else 600}" font-size="{24 if square else 32}" fill="#a9bfb3">{html.escape(subtitle)}</text>
<text x="80" y="1000" font-size="{24 if square else 30}" fill="#e9c46a" font-weight="600">iPhone · iPad · Mac · Apple TV</text>
</g><rect x="80" y="{510 if square else 650}" width="110" height="5" rx="2.5" fill="#e9c46a"/>
<image href="{shot}" x="{art_x}" y="{art_y}" width="{art_w}" height="{art_w*2622/1206:.2f}"/>
</svg>'''
   put(path.with_suffix('.svg'),svg)
   pad_x=76 if square else 96;pad_top=76 if square else 86
   hl_size=64 if square else 82;sub_size=28 if square else 36
   phone_w=352 if square else 432;phone_h=int(phone_w*2622/1206)
   phone_right=68 if square else 128;phone_top=300 if square else 112
   phone_rad=46 if square else 56;screen_rad=38 if square else 46;pad_px=8 if square else 10
   di_w=86 if square else 104;di_h=24 if square else 28;di_top=12 if square else 14
   max_text_w=width-pad_x-phone_w-phone_right-56
   html_doc=f'''<!doctype html><html><head><meta charset="utf-8"><style>
*{{box-sizing:border-box;margin:0;padding:0}}
html,body,.canvas{{width:{width}px;height:{height}px;overflow:hidden;font-family:-apple-system,BlinkMacSystemFont,"SF Pro Display",sans-serif;-webkit-font-smoothing:antialiased}}
.canvas{{position:relative;background:linear-gradient(168deg,#102a20 0%,#0b1f17 50%,#091410 100%)}}
.bg-ocean,.grain{{position:absolute;inset:0;width:100%;height:100%}}
.bg-ocean{{z-index:1}}.grain{{z-index:40;opacity:.045;mix-blend-mode:overlay;pointer-events:none}}
.content{{position:relative;z-index:10;padding:{pad_top}px 0 0 {pad_x}px;max-width:{pad_x+max_text_w}px;height:100%;display:flex;flex-direction:column;justify-content:space-between;padding-bottom:{pad_top}px}}
.brand{{display:flex;align-items:center;gap:20px}}
.brand img{{width:{88 if square else 100}px;height:{78 if square else 90}px;filter:drop-shadow(0 10px 18px rgba(0,0,0,.35))}}
.brand-name{{font-family:"SF Pro Rounded",sans-serif;font-size:{52 if square else 62}px;font-weight:800;letter-spacing:-.025em;color:#f4f1e8}}
.copy{{margin-top:{10 if square else -10}px}}
.eyebrow-row{{display:flex;align-items:center;gap:14px;margin-bottom:22px}}
.eyebrow-line{{width:42px;height:4px;border-radius:2px;background:#e9c46a}}
.eyebrow{{font-size:{22 if square else 26}px;font-weight:700;color:#e9c46a}}
h1{{font-family:"SF Pro Rounded","SF Pro Display",sans-serif;font-size:{hl_size}px;font-weight:800;line-height:1.06;letter-spacing:-.03em;color:#f4f1e8}}
.sub{{margin-top:24px;font-size:{sub_size}px;font-weight:450;line-height:1.35;color:#a9bfb3}}
.platforms{{font-size:{22 if square else 28}px;font-weight:600;color:#d6e3dc;letter-spacing:.01em}}
.platforms span{{color:#e9c46a;margin:0 10px}}
.phone-stage{{position:absolute;right:{phone_right}px;top:{phone_top}px;width:{phone_w}px;height:{phone_h}px;transform:rotate(2deg);z-index:15}}
.phone-shell{{width:100%;height:100%;border-radius:{phone_rad}px;padding:{pad_px}px;background:linear-gradient(145deg,#4b5650 0%,#202723 32%,#131815 72%,#353f39 100%);box-shadow:inset 0 1.5px 2px rgba(255,255,255,.25),0 38px 85px rgba(0,0,0,.62)}}
.phone-screen-wrap{{position:relative;width:100%;height:100%;border-radius:{screen_rad}px;overflow:hidden;background:#0d100e}}
.phone-screen-wrap img{{width:100%;height:100%;object-fit:cover;display:block}}
.dynamic-island{{position:absolute;top:{di_top}px;left:50%;transform:translateX(-50%);width:{di_w}px;height:{di_h}px;border-radius:16px;background:#050605;z-index:5}}
</style></head><body><div class="canvas">
<svg class="bg-ocean" viewBox="0 0 {width} {height}" preserveAspectRatio="none" fill="none" xmlns="http://www.w3.org/2000/svg">
  <defs><linearGradient id="ray-{uid}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#8ae8ba"/><stop offset="1" stop-color="#102a20" stop-opacity="0"/></linearGradient></defs>
  <polygon points="{int(width*0.64)},-20 {width+30},-20 {int(width*0.80)},{int(height*0.82)} {int(width*0.50)},{int(height*0.82)}" fill="url(#ray-{uid})" opacity="0.15"/>
  <path d="M-30 {int(height*0.52)} C{int(width*0.26)} {int(height*0.42)} {int(width*0.54)} {int(height*0.60)} {int(width*0.82)} {int(height*0.49)} C{int(width*0.92)} {int(height*0.45)} {int(width*0.97)} {int(height*0.47)} {width+30} {int(height*0.50)} L{width+30} {height+30} L-30 {height+30} Z" fill="#143628" fill-opacity="0.72"/>
  <path d="M-30 {int(height*0.74)} C{int(width*0.28)} {int(height*0.66)} {int(width*0.58)} {int(height*0.80)} {int(width*0.86)} {int(height*0.70)} L{width+30} {int(height*0.72)} L{width+30} {height+30} L-30 {height+30} Z" fill="#194432" fill-opacity="0.50"/>
  <path d="M-30 {int(height*0.49)} C{int(width*0.26)} {int(height*0.39)} {int(width*0.54)} {int(height*0.57)} {int(width*0.82)} {int(height*0.46)} C{int(width*0.92)} {int(height*0.42)} {int(width*0.97)} {int(height*0.44)} {width+30} {int(height*0.47)}" stroke="#4fe09a" stroke-opacity="0.22" stroke-width="3" stroke-linecap="round"/>
  <path d="M-30 {int(height*0.51)} C{int(width*0.26)} {int(height*0.41)} {int(width*0.54)} {int(height*0.59)} {int(width*0.82)} {int(height*0.48)} C{int(width*0.92)} {int(height*0.44)} {int(width*0.97)} {int(height*0.46)} {width+30} {int(height*0.49)}" stroke="#e9c46a" stroke-opacity="0.18" stroke-width="2" stroke-linecap="round"/>
  <circle cx="{int(width*0.92)}" cy="{int(height*0.18)}" r="10" fill="#e9c46a" fill-opacity="0.34"/>
  <circle cx="{int(width*0.95)}" cy="{int(height*0.14)}" r="6" fill="#4fe09a" fill-opacity="0.34"/>
</svg>
<div class="content">
  <div class="brand"><img src="{mark}" alt="Ephyrio"/><span class="brand-name">Ephyrio</span></div>
  <div class="copy">
    <div class="eyebrow-row"><span class="eyebrow-line"></span><span class="eyebrow">Jellyfin Music</span></div>
    <h1>{html.escape(headline)}</h1>
    <p class="sub">{html.escape(subtitle)}</p>
  </div>
  <div class="platforms">iPhone<span>·</span>iPad<span>·</span>Mac<span>·</span>Apple TV</div>
</div>
<div class="phone-stage"><div class="phone-shell"><div class="phone-screen-wrap"><div class="dynamic-island"></div><img src="{shot}" alt="Ephyrio"/></div></div></div>
<svg class="grain" xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}"><filter id="n"><feTurbulence type="fractalNoise" baseFrequency="0.82" numOctaves="3" stitchTiles="stitch"/></filter><rect width="100%" height="100%" filter="url(#n)"/></svg>
</div></body></html>'''
   jobs.append((path.with_suffix('.png'),width,height,html_doc))
   cards.append(f'<a href="{locale}/{size}.png"><img src="{locale}/{size}.png"><span>{locale} / {size}</span></a>')
 def render_one(item):
  png_path,width,height,doc=item
  with tempfile.TemporaryDirectory(prefix='ephyrio-soc-') as tmp:
   tp=Path(tmp);hf=tp/'card.html';rp=tp/'raw.png';hf.write_text(doc,encoding='utf-8')
   subprocess.run([chrome,'--headless=new','--disable-gpu','--no-sandbox','--hide-scrollbars','--force-device-scale-factor=1',f'--window-size={width},{height}',f'--screenshot={rp}',hf.as_uri()],check=True,capture_output=True,timeout=60)
   subprocess.run(['magick',str(rp),'-crop',f'{width}x{height}+0+0','+repage','-colorspace','sRGB','-alpha','off','-depth','8','-define','png:color-type=2',str(png_path)],check=True,capture_output=True,timeout=60)
  raw=png_path.read_bytes();assert struct.unpack('>II',raw[16:24])==(width,height) and raw[25]==2
 with ThreadPoolExecutor(max_workers=min(4,os.cpu_count() or 4)) as pool:
  list(pool.map(render_one,jobs))
 put(output/'index.html','<!doctype html><meta charset="utf-8"><title>Ephyrio promotional drafts</title><style>body{font:16px system-ui;background:#091410;color:#f4f1e8;margin:32px}main{display:grid;grid-template-columns:repeat(2,1fr);gap:24px}img{width:100%;border-radius:10px}a{color:#f4f1e8}span{display:block;margin-top:8px}</style><h1>Promotional drafts — owner review</h1><p>Original identity and real iPhone UI. These are social graphics, not App Store screenshot slots.</p><main>'+''.join(cards)+'</main>')
 print('Rendered',len(cards),'promotional PNGs and editable SVGs.',flush=True)

def package(output):
 subprocess.run([sys.executable,str(ROOT/'scripts/create-store-creative.py'),'--output',str(output/'creative'),'--verify'],check=True)
 manifest=json.loads((output/'screenshots/manifest.json').read_text())
 count=len(manifest['files'])
 mac_complete=sum(r['path'].startswith('Mac/') for r in manifest['files'])==30
 mac_status='All thirty Mac screenshots are included as real native window captures.' if mac_complete else 'Mac screenshots are pending a working desktop/sandbox session.'
 readme=f'''Ephyrio 1.0 — store preparation draft

Includes {count} verified RGB native screenshots, twelve promotional PNGs with editable SVGs,
three App Store header/search/universal PNGs with editable SVGs, and eighteen localized platform text sets.
Open screenshots/index.html, promotional/index.html and creative/index.html.
Languages: English, Portuguese (Brazil), Spanish, German, French and Italian.

{mac_status} Optional App Store product-page preview videos are not included; App Review demonstration videos are separate.
Latest owner-reported review status: iOS 1.0 is ready for distribution; macOS 1.0 was rejected under 4.1(c)
for the former subtitle. The last shared App Store Connect view showed tvOS awaiting review; check its current status.
See docs/release/HANDOFF.md for NAS setup, signing, owner declarations and TestFlight checks.
Rebuild this kit from tracked sources with python3 scripts/rebuild-release-materials.py.
See docs/release/REGENERATING.md for dependencies and optional demo-audio generation.
Original demo audio is delivered separately as Ephyrio-Demo-Catalog.zip.
No private endpoint, authentication credential or signing artifact belongs in this package.
'''
 put(output/'STORE-KIT-README.txt',readme)
 entries=[(output/'STORE-KIT-README.txt',Path('README.txt'))]
 for folder in ['metadata','screenshots','promotional','creative']:
  entries += [(p,p.relative_to(output)) for p in sorted((output/folder).rglob('*'))
              if p.is_file() and not any(part.startswith('.') for part in p.relative_to(output).parts)]
 entries += [(p,p.relative_to(ROOT)) for p in sorted((ROOT/'docs/release').rglob('*'))
             if p.is_file() and not any(part.startswith('.') for part in p.relative_to(ROOT).parts)]
 archive=output/'Ephyrio-Store-Kit-Draft.zip'
 sums=''.join(hashlib.sha256(p.read_bytes()).hexdigest()+'  '+target.as_posix()+'\n' for p,target in entries)
 with zipfile.ZipFile(archive,'w',zipfile.ZIP_DEFLATED) as z:
  for p,target in entries:z.write(p,target)
  z.writestr('SHA256SUMS',sums)
 with zipfile.ZipFile(archive) as z:assert z.testzip() is None
 print('Packaged',len(entries),'files:',archive,flush=True)

if __name__=='__main__':
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--source',type=Path,default=ROOT/'docs/release/METADATA.draft.json');p.add_argument('--output',type=Path,default=ROOT/'build/release-materials');p.add_argument('--graphics',action='store_true');p.add_argument('--package',action='store_true');a=p.parse_args()
 metadata(a.source,a.output/'metadata')
 if a.graphics:graphics(a.output/'promotional',a.output/'screenshots')
 if a.package:package(a.output)
