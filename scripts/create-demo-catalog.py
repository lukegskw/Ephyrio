#!/usr/bin/env python3
"""Render original instrumental demo audio and a Jellyfin-ready, credential-free catalog."""
import argparse, array, hashlib, json, math, random, shutil, subprocess, tempfile, wave, zipfile
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
ALBUMS = [
    ('glass-tides','Nova Reyes','Glass Tides',2024,'Ambient', [('Low Tide',222),('Glass Tides',248),('Harbor Lights over the Northern Coast',195)]),
    ('ember-hours','The Parallels','Ember Hours',2022,'Electronic', [('Amber Current',112),('Night Lines',126),('Fading Stations',108)]),
    ('static-bloom','Okaro','Static Bloom',2021,'Electronic', [('Soft Circuit',102),('Under the Signal',118),('Static Bloom',124)]),
    ('fieldnotes','Mira Vale','Fieldnotes from the Northern Coast',2023,'Ambient', [('Salt Air',120),('Lanterns',132),('Northern Drift',116)]),
]
RATE=22050

def run(args):
    subprocess.run(args,check=True,stdout=subprocess.DEVNULL,stderr=subprocess.PIPE)

def render_loop(path, seed, electronic):
    rng=random.Random(seed)
    bpm=76+(seed%5)*4; beat=60/bpm; duration=32*beat
    roots=[48,53,45,55] if seed%2 else [45,50,53,48]
    scale=[0,2,3,7,10,12,14,15]; melody=[rng.choice(scale) for _ in range(16)]
    out=array.array('h')
    for i in range(int(duration*RATE)):
        t=i/RATE; b=t/beat; bar=int(b/4); phase=b%1
        root=roots[(bar//2)%4]
        f=lambda midi:440*2**((midi-69)/12)
        pad=sum(math.sin(math.tau*f(root+n)*t) for n in (0,7,12))/3
        pad*=.17*(.82+.18*math.sin(math.tau*t/duration))
        note=melody[int(b*2)%16]+root+12; attack=(b*2)%1
        pluck=(math.sin(math.tau*f(note)*t)+.22*math.sin(math.tau*f(note)*2*t))*math.exp(-5*attack)*.17
        bass=math.sin(math.tau*f(root-12)*t)*math.exp(-2*phase)*.15
        kick=math.sin(math.tau*(48*t+4*(1-math.exp(-18*phase))))*math.exp(-22*phase)*(.12 if electronic else .045)
        shimmer=math.sin(math.tau*(2920+seed*7)*t)*math.exp(-50*((b*2)%1))*.015
        value=pad+pluck+bass+kick+shimmer
        pan=.025*math.sin(math.tau*t/8)
        out.extend((int(max(-.9,min(.9,value+pan*pad))*32767),int(max(-.9,min(.9,value-pan*pad))*32767)))
    if __import__('sys').byteorder!='little':out.byteswap()
    with wave.open(str(path),'wb') as w:w.setnchannels(2);w.setsampwidth(2);w.setframerate(RATE);w.writeframes(out)

def build(output,covers):
    output.mkdir(parents=True,exist_ok=True);media=output/'media';media.mkdir(exist_ok=True)
    manifest={'project':'Ephyrio demonstration catalog','version':1,'provenance':'Original deterministic synth compositions; fictional performers; no sampled/commercial recordings. Cover generation prompts are documented separately.','tracks':[]}
    with tempfile.TemporaryDirectory(prefix='ephyrio-demo-audio-') as temp:
        for album_index,(identifier,artist,album,year,genre,tracks) in enumerate(ALBUMS):
            folder=media/artist/album;folder.mkdir(parents=True,exist_ok=True)
            cover=covers/(identifier+'.png') if covers else None
            if cover and cover.exists():
                run(['ffmpeg','-y','-i',str(cover),'-vf','scale=1000:1000','-q:v','2',str(folder/'cover.jpg')])
                shutil.copyfile(folder/'cover.jpg', folder.parent/'folder.jpg')
            for index,(title,seconds) in enumerate(tracks,1):
                loop=Path(temp)/'loop.wav';render_loop(loop,37+album_index*11+index,genre=='Electronic')
                ext='flac' if album_index==0 and index==1 else 'm4a'
                path=folder/f'{index:02d} - {title}.{ext}'
                cmd=['ffmpeg','-y','-stream_loop','-1','-i',str(loop)]
                if cover and cover.exists():cmd+=['-i',str(folder/'cover.jpg'),'-map','0:a','-map','1:v','-c:v','mjpeg','-disposition:v','attached_pic']
                cmd+=['-t',str(seconds),'-af',f'afade=t=in:d=2,afade=t=out:st={seconds-4}:d=4','-ar','44100','-c:a','flac' if ext=='flac' else 'aac']
                if ext=='m4a':cmd+=['-b:a','160k','-movflags','+faststart']
                for k,v in {'title':title,'artist':artist,'album_artist':artist,'album':album,'date':str(year),'track':str(index),'genre':genre,'comment':'Original Ephyrio demonstration recording; fictional artist.'}.items():cmd+=['-metadata',f'{k}={v}']
                cmd+=[str(path)];run(cmd)
                probe=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_format','-show_streams','-of','json',str(path)],text=True))
                assert abs(float(probe['format']['duration'])-seconds)<.2
                assert probe['format']['tags'].get('title',probe['format']['tags'].get('TITLE'))==title
                manifest['tracks'].append({'path':str(path.relative_to(output)),'artist':artist,'album':album,'title':title,'track':index,'duration':seconds,'sha256':hashlib.sha256(path.read_bytes()).hexdigest()})
                print('Rendered',identifier,index,ext,flush=True)
    playlist=media/'Coastal evenings.m3u8'
    playlist.write_text('#EXTM3U\n'+''.join(f"#EXTINF:{t['duration']},{t['artist']} - {t['title']}\n{Path(t['path']).relative_to('media')}\n" for t in manifest['tracks']))
    (output/'catalog.json').write_text(json.dumps(manifest,indent=2,ensure_ascii=False)+'\n')
    (output/'README.txt').write_text('''Ephyrio demonstration catalog\n\nCopy the CONTENTS of media/ to <your-demo-media-folder> on your server.\nThe Jellyfin Music library path inside the demo container is /data/music.\nThis package contains 4 albums, 4 fictional performers and 12 original instrumental recordings.\nLow Tide is FLAC; the other tracks are AAC/M4A for direct-play/transcoding/download checks.\nEmbedded tags and covers are included when built with --covers. No account credentials or server URLs are included.\n\nIn the demo library settings, disable online metadata/image providers to retain these fictional identities and original covers.\nScan the library after copying. Create a normal reviewer-owned playlist from the included track list if the M3U is not imported.\nMark one song, album and artist as favorites for the reviewer. Use that account, not the administrator, in App Review.\nThe generated artist identities do not represent real performers. Review the material before public release.\n''')
    files=[p for p in output.rglob('*') if p.is_file() and p.name!='SHA256SUMS']
    (output/'SHA256SUMS').write_text(''.join(hashlib.sha256(p.read_bytes()).hexdigest()+'  '+p.relative_to(output).as_posix()+'\n' for p in sorted(files)))
    archive=output.parent/'Ephyrio-Demo-Catalog.zip'
    with zipfile.ZipFile(archive,'w',zipfile.ZIP_DEFLATED) as z:
        for p in output.rglob('*'):
            if p.is_file():z.write(p,p.relative_to(output))
    print('Validated tracks:',len(manifest['tracks']),'Package:',archive,flush=True)

def verify(output):
    count=0
    for line in (output/'SHA256SUMS').read_text().splitlines():
        checksum,name=line.split('  ',1);p=output/name
        if hashlib.sha256(p.read_bytes()).hexdigest()!=checksum:raise SystemExit('Checksum mismatch: '+name)
        count+=1
    print('Verified',count,'catalog files.')

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--output',type=Path,default=ROOT/'build/release-materials/demo-catalog');p.add_argument('--covers',type=Path);p.add_argument('--verify',action='store_true');a=p.parse_args()
    verify(a.output) if a.verify else build(a.output,a.covers)
