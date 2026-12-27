import sys, struct, plistlib, os, glob

def u32(b,o): return struct.unpack_from('<I',b,o)[0]

def thin_slices(b):
    magic = struct.unpack_from('>I',b,0)[0]
    if magic in (0xcafebabe,0xcafebabf):
        n = struct.unpack_from('>I',b,4)[0]; out=[]
        for i in range(n):
            if magic==0xcafebabe:
                ct,cs,off,sz,al = struct.unpack_from('>IIIII',b,8+i*20)
            else:
                ct,cs,off,sz,al,_ = struct.unpack_from('>IIQQII',b,8+i*32)
            out.append((ct,b[off:off+sz]))
        return out
    return [(u32(b,4),b)]

def ver(v): return f"{v>>16}.{(v>>8)&0xff}.{v&0xff}"

def scan(path):
    b=open(path,'rb').read()
    res=[]
    for ct,m in thin_slices(b):
        if u32(m,0)!=0xfeedfacf: continue
        ncmds=u32(m,16); off=32
        info={'cpu':hex(ct),'dylibs':[], 'crypt':None,'minos':None,'sdk':None,'imports':[]}
        fix=None
        for _ in range(ncmds):
            cmd,size=struct.unpack_from('<II',m,off)
            if cmd in (0xc,0x80000018,0x8000001f,0x80000023):  # load, weak, reexport, upward
                no=u32(m,off+8); name=m[off+no:off+size].split(b'\0')[0].decode()
                info['dylibs'].append((name,'WEAK' if cmd==0x80000018 else ''))
            elif cmd==0x2c:  # encryption_info_64
                info['crypt']=u32(m,off+16)
            elif cmd==0x32:
                info['minos']=ver(u32(m,off+12)); info['sdk']=ver(u32(m,off+16))
            elif cmd==0x25:  # version_min_iphoneos
                info['minos']=ver(u32(m,off+8)); info['sdk']=ver(u32(m,off+12))
            elif cmd==0x80000034:
                fix=struct.unpack_from('<II',m,off+8)
            off+=size
        if fix:
            fo,fs=fix; h=m[fo:fo+fs]
            _,_,imp_off,sym_off,cnt,fmt,_=struct.unpack_from('<IIIIIII',h,0)
            for i in range(cnt):
                if fmt==1:
                    v=u32(h,imp_off+i*4); lib=v&0xff; weak=(v>>8)&1; no=v>>9
                elif fmt==2:
                    v=u32(h,imp_off+i*8); lib=v&0xff; weak=(v>>8)&1; no=v>>9
                else:
                    v=struct.unpack_from('<Q',h,imp_off+i*8)[0]; lib=v&0xffff; weak=(v>>16)&1; no=v>>32
                start=sym_off+no
                nm=h[start:h.index(b'\0',start)].decode('utf8','replace')
                if (fmt!=3 and lib>=0xf0) or (fmt==3 and lib>=0xfff0): lib=lib-0x100 if fmt!=3 else lib-0x10000
                info['imports'].append((lib,weak,nm))
        res.append(info)
    return res

app=sys.argv[1]
with open(os.path.join(app, 'Info.plist'), 'rb') as f:
    targets = [os.path.join(app, plistlib.load(f)['CFBundleExecutable'])]
targets+=glob.glob(os.path.join(app,'Frameworks','*.framework'))
targets+=glob.glob(os.path.join(app,'PlugIns','*.appex'))
for t in targets:
    if os.path.isdir(t):
        pl=plistlib.load(open(os.path.join(t,'Info.plist'),'rb'))
        exe=os.path.join(t,pl['CFBundleExecutable'])
        print(f"== {os.path.basename(t)}  plist MinimumOSVersion={pl.get('MinimumOSVersion')}")
    else:
        exe=t
        pl=plistlib.load(open(os.path.join(app,'Info.plist'),'rb'))
        print(f"== MAIN {pl.get('CFBundleShortVersionString')} ({pl.get('CFBundleVersion')}) plist MinimumOSVersion={pl.get('MinimumOSVersion')}")
    for s in scan(exe):
        print(f"   cpu={s['cpu']} cryptid={s['crypt']} minos={s['minos']} sdk={s['sdk']} imports={len(s['imports'])}")
        sysd=[d for d in s['dylibs'] if d[0].startswith('/System')]
        if '-v' in sys.argv:
            for d in sysd: print('     ',d[1],d[0])
        # dump strong imports from system libs to file
        with open(exe+'.imports.txt','w',encoding='utf8') as f:
            for lib,weak,nm in s['imports']:
                ln = s['dylibs'][lib-1][0] if lib>0 else str(lib)
                f.write(f"{'W' if weak else 'S'}\t{ln}\t{nm}\n")
