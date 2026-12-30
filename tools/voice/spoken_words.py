"""Reference for `SpokenWords` (Swift: PofudukCore/Speech/SpokenWords.swift, Kotlin: core/speech/SpokenWords.kt).

Turns a sentence into the spelled-out, lower-case text the on-device voice can read. The two ports follow this scanner line by
line and must give the same answers: `python tools/voice/spoken_words.py` rewrites golden/spoken-cases.json from
golden/spoken-pairs.txt, checks the pairs, and both test suites read the result. No packages needed.
"""
import json, pathlib, random, re
import unicodedata
ONES='sıfır bir iki üç dört beş altı yedi sekiz dokuz'.split(); TENS=' on yirmi otuz kırk elli altmış yetmiş seksen doksan'.split(' ')
SCALE=['','bin','milyon','milyar']
def cardinal(d):                                   # d = ASCII digits, no dots
    z=len(d)-len(d.lstrip('0'))
    if z==len(d) or len(d)-z>12: return ' '.join(ONES[int(c)] for c in d)
    out=['sıfır']*z; d=d[z:]; d='0'*(-len(d)%3)+d; n=len(d)//3
    for g in range(n):
        h,t,o=(int(c) for c in d[3*g:3*g+3]); s=SCALE[n-1-g]
        if not(h or t or o): continue
        if h: out+=([ONES[h]] if h>1 else [])+['yüz']
        if t: out.append(TENS[t])
        if o and not(s=='bin' and o==1 and not h and not t): out.append(ONES[o])
        if s: out.append(s)
    return ' '.join(out)
ORD=dict(zip('sıfır bir iki üç dört beş altı yedi sekiz dokuz on yirmi otuz kırk elli altmış yetmiş seksen doksan yüz bin milyon milyar'.split(),
 'sıfırıncı birinci ikinci üçüncü dördüncü beşinci altıncı yedinci sekizinci dokuzuncu onuncu yirminci otuzuncu kırkıncı ellinci altmışıncı yetmişinci sekseninci doksanıncı yüzüncü bininci milyonuncu milyarıncı'.split()))
def ordinal(d): w=cardinal(d).split(' '); w[-1]=ORD[w[-1]]; return ' '.join(w)
def glue(word,suffix):
    if not suffix: return word
    if word.endswith('dört') and suffix[0] in 'aeıioöuü': word=word[:-1]+'d'
    return word+suffix
NAME=dict(zip('abcçdefgğhıijklmnoöprsştuüvyzqwx','a be ce çe de e fe ge ğe he ı i je ke le me ne o ö pe re se şe te u ü ve ye ze kü ve iks'.split()))
PHRASE={'Paris Saint-Germain':'pari sen jermen','Bayern Munich':'bayern münih','Los Angeles':'los anceles','Omonia 29M':'omonia yirmi dokuz mayıs','MAC³PARK':'mak park',
 'Manchester':'mançester','Washington':'vaşington','Liverpool':'liverpul','sweatshirt':'svetşört','Sweatshirt':'svetşört','Naxçıvan':'nahçıvan','New York':'niv york','Chelsea':'çelsi',
 'Leipzig':'laypzig','Schalke':'şalke','Chicago':'şikago','St Joseph':'sent cozef','Dr.':'doktor','St.':'sankt','St':'sent','D.':'dom'}
CAPS={'FC':'fe ce','FK':'fe ke','SK':'se ke','SFK':'se fe ke','UEFA':'uefa','NOAA':'noa','ICON':'ikon','GEM':'gem','CAPE':'keyp','CIN':'sin','CSKA':'ceska','ETO':'eto','UNA':'una','UTA':'uta',
 'ADO':'ado','OFI':'ofi','NEC':'nek','PEC':'pek','DAC':'dats','MOL':'mol','JYSK':'yusk','GAIS':'gais','II':'iki','III':'üç','ENSO':'enso'}
FOREIGN=('istra','ivan','ibrox','iduna','ion','iraklis','idrottsparken','illovszky','imps','innsbruck')
UNIT=[('°C/km','derece bölü kilometre'),('°C','derece'),('°','derece'),('mm','milimetre'),('cm','santimetre'),('km','kilometre'),('m','metre'),('K','kelvin')]   # longest first
GLUED={'hektopaskal','kilogram','saniye','derece','metre','kilometre','milimetre','santimetre','kelvin','sıfır','delta'}
FOLD={'â':'a','î':'i','û':'u','ø':'ö','ő':'ö','œ':'ö','ű':'ü','ä':'e','æ':'e','å':'o','š':'ş','ș':'ş','ś':'s','č':'ç','ć':'ç','ž':'j','ż':'j','ź':'z','ñ':'ny','ț':'ts','ţ':'ts','ł':'l','đ':'c','ð':'d','þ':'t','ß':'ss','ə':'e','ħ':'h','ŋ':'n','w':'v','q':'k','x':'ks'}
CLEAN={'’':"'",'‘':"'",'ʼ':"'",'´':"'",'`':"'",'“':'"','”':'"','„':'"','«':'"','»':'"','–':'-','—':'-','−':'-','…':'.','\u00a0':' ','\t':' ','\n':' ','\r':' '}
VOWELS='aeıioöuü'
def low(c): return {'İ':'i','I':'ı'}.get(c) or c.lower()
def fold1(c):                                      # one letter -> model letters
    c=low(c)
    if c in 'çğıöşü' or 'a'<=c<='z' and c not in 'wqx': return c
    if c in FOLD: return FOLD[c]
    return ''.join(x if x not in FOLD else FOLD[x] for x in unicodedata.normalize('NFKD',c) if 'a'<=x<='z')
def fold(w): return ''.join(fold1(c) for c in w)
isd=lambda c:'0'<=c<='9'
small=lambda w:''.join(c.lower()[0] for c in w)     # without the Turkish i/ı rule
isl=lambda c:c.isalpha()
isu=lambda c:c.isupper()
def word(w,alone=True):                            # one run of letters -> spoken words
    if w in CAPS: return CAPS[w]
    if all(isu(c) for c in w):
        if len(w)==1: return NAME.get(fold1(w) if w not in 'IQWX' else {'I':'ı','Q':'q','W':'w','X':'x'}[w],fold1(w))
        if len(w)<=5:
            plain=[('i' if c=='I' else low(c)) for c in w]; base=[(fold1(c) or 'x')[0] if c not in 'wqx' else c for c in plain]
            v=[c in VOWELS for c in base]; run=best=0
            for x in v: run=0 if x else run+1; best=max(best,run)
            if len(w)<=3 or not any(v) or not(v[0] or v[1]) or best>=3: return ' '.join(NAME.get(c,c) for c in base)
    if alone and len(w)==1 and low(w) in NAME and low(w) not in VOWELS: return NAME[low(w)]   # "f", "x"; not d'Escaldes
    out=[]
    for i,c in enumerate(w):
        if c=='I':
            nxt=next((low(x) for x in unicodedata.normalize('NFD',w[i+1:]) if low(x) in VOWELS),'')
            inner=i>0 and any(x.islower() for x in w)          # TransINVEST
            start=i==0 and (nxt in 'eiöü' and nxt!='' and not isu(w[1:2]) or small(w).startswith(FOREIGN))
            out.append('i' if inner or start else 'ı')
        else: out.append(fold1(c))
    return ''.join(out)
def stage2(t):
    c=[CLEAN.get(x,x) for x in t]; n=len(c); s=''.join(c); at=lambda i: c[i] if 0<=i<n else ' '
    alnum=lambda ch:isd(ch) or isl(ch)
    pieces=[]; pre=''                              # piece = [text, start, end]
    def put(text,a,b):
        nonlocal pre
        if any(isl(x) for x in text): pieces.append([pre+text,a,b]); pre=''
    def tail(p):
        if pieces: pieces[-1][0]=(pieces[-1][0][:-1] if p in '.!?' and pieces[-1][0][-1] in ',;:' else pieces[-1][0])+p
    def digits(i):
        j=i
        while isd(at(j)): j+=1
        if 1<=j-i<=3:                              # 7.100  1.234.567
            k=j
            while at(k)=='.' and isd(at(k+1)) and isd(at(k+2)) and isd(at(k+3)) and not isd(at(k+4)): k+=4
            j=k
        return s[i:j].replace('.',''),j
    def suffix(i):                                 # 'ye -> ('ye', end)
        if at(i)!="'" or not isl(at(i+1)): return '',i
        j=i+1
        while isl(at(j)): j+=1
        return fold(s[i+1:j]),j
    def number(i):                                 # integer or decimal -> (int, frac or None, end)
        a,j=digits(i)
        if at(j)==',' and isd(at(j+1)):
            k=j+1
            while isd(at(k)): k+=1
            return a,s[j+1:k],k
        return a,None,j
    def say(a,f,suf,percent):
        if f is None or not f.strip('0'): return glue(cardinal(a),suf)
        if f=='5' and not suf and not percent: return 'yarım' if not a.strip('0') else cardinal(a)+' buçuk'
        return glue(cardinal(a)+' virgül '+cardinal(f),suf)
    def ordinalDot(j):                             # "5. gün", "1. FC"
        if at(j)!='.' or at(j+1)!=' ': return False
        k=j+1
        while at(k)==' ' and k<n: k+=1
        return k<n and isl(at(k)) and (not isu(at(k)) or s[k:k+2]=='FC' and not alnum(at(k+2)))
    def dash(j):                                   # range dash between two digits, spaces allowed
        k=j+(at(j)==' ')
        if at(k)!='-': return None
        k+=1; k+=(at(k)==' ')
        return k if isd(at(k)) else None
    def unit(i):
        for u,r in UNIT:
            if s.startswith(u,i) and not alnum(at(i+len(u))) and at(i+len(u))!='/': return r,i+len(u)
        return None
    i=0
    while i<n:
        ch=c[i]; prev=at(i-1)
        if ch==' ':
            if at(i+1)=='-' and at(i+2)==' ':       # spaced dash
                if pieces and pieces[-1][0][-1] not in ',.;:!?': tail(',')
                i+=2; continue
            i+=1; continue
        hit=next((p for p in sorted(PHRASE,key=len,reverse=True) if t.startswith(p,i) and not alnum(prev) and not(alnum(p[-1]) and alnum(at(i+len(p))))),None)
        if hit and not(hit in('St','D.','St.') and i+len(hit)>=n):
            put(PHRASE[hit],i,i+len(hit)); i+=len(hit); suf,j=suffix(i)
            if suf: pieces[-1][0]+="'"+suf; pieces[-1][2]=j; i=j
            continue
        a=i; sign=''
        if ch in '+-' and not alnum(prev) and prev!=')' and (isd(at(i+1)) or at(i+1)=='%' and isd(at(i+2))): sign='artı ' if ch=='+' else 'eksi '; i+=1
        percent=at(i)=='%' and isd(at(i+1)); i+=percent
        if isd(at(i)):
            head=sign+('yüzde ' if percent else ''); x,f,j=number(i); k=dash(j)
            if k is not None:                      # range
                y,g,e=number(k)
                if f is None and g is None and ordinalDot(e): put(head+ordinal(x)+' ila '+ordinal(y),a,e+1); i=e+1; continue
                head+=say(x,f,'',percent)+' ila '; x,f,j=y,g,e
            elif f is None and ordinalDot(j): put(head+ordinal(x),a,j+1); i=j+1; continue
            e=j+(at(j)==' ')
            for u in ('km/saat','km/sa'):           # 12 km/sa -> saatte on iki kilometre
                if s.startswith(u,e) and not alnum(at(e+len(u))):
                    suf,z=suffix(e+len(u)); put('saatte '+head+say(x,f,'',percent)+' '+glue('kilometre',suf),a,z); i=z; break
            else:
                suf,z=suffix(j); put(head+say(x,f,suf,percent),a,z); i=z
                e=i+(at(i)==' '); r=unit(e) if not suf else None
                if r: suf,z=suffix(r[1]); put(glue(r[0],suf),e,z); i=z
            continue
        if sign: i=a
        if ch=='°' or prev=='(' and unit(i) and at(unit(i)[1])==')':
            r=unit(i) or ('derece',i+1); suf,z=suffix(r[1]); put(glue(r[0],suf),i,z); i=z; continue
        if isl(ch):
            if isu(ch) and at(i+1)=='.' and isu(at(i+2)) and at(i+3)=='.':   # A.Ş. J.K.
                j=i; o=[]
                while isu(at(j)) and at(j+1)=='.': o.append(word(c[j])); j+=2
                put(' '.join(o),i,j); i=j; continue
            j=i
            while isl(at(j)): j+=1
            if s[i:j]!='çarpı':                     # stage 1 glues it: 2çarpıCAPE
                if s.startswith('çarpı',i) and isu(at(i+5)): j=i+5
                else:
                    k=s.find('çarpı',i+1,j)
                    if k>0 and isu(at(k-1)): j=k
            w=s[i:j]; other=None
            for u,r in (('km/saat','kilometre bölü saat'),('km/sa','kilometre bölü saat'),('kilometre/saat','kilometre bölü saat'),('metre/saniye','metre bölü saniye')):
                if small(s[i:i+len(u)])==u and not alnum(at(i+len(u))): other=(r,i+len(u)); break
            if other: suf,z=suffix(other[1]); put(glue(other[0],suf),i,z); i=z; continue
            suf,z=suffix(j); spoken=word(t[i:j],not suf)
            if suf: spoken=glue(spoken,suf) if spoken in GLUED else spoken+"'"+suf
            if len(w)==1 and isu(w) and at(j)=='.' and not suf and j+1<n: z=j+1   # "J. Name": no sentence end
            put(spoken,i,z); i=z; continue
        if ch in '=+&%': put({'=':'eşittir','+':'artı','&':'ve','%':'yüzde'}[ch],i,i+1)
        elif ch=='.' and (isd(prev) and isd(at(i+1)) or isl(prev) and at(i+1).islower()): put('nokta',i,i+1)
        elif ch==':' and isd(prev) and isd(at(i+1)): pass
        elif ch=='(' or ch=='"' and (prev==' ' or prev=='(') and at(i+1)!=' ': pre+=ch
        elif ch in ',.!?:;)"': tail(ch)
        i+=1
    if pieces:
        x=pieces[-1][0]
        if x.rstrip('"\')')[-1:] not in ('.','!','?'):
            pieces[-1][0]=x.rstrip(',;:- ')+'.'
    return pieces
def spoken(sentence,stage1):                       # -> text, [(word, subtitle start, length)]
    s1=stage1(sentence); out=[]
    for text,a,b in stage2(s1.text):
        x=s1.range(a,1); y=s1.range(b-1,1); lo=min(x[0],y[0]); hi=max(x[0]+x[1],y[0]+y[1])
        out+=[(w,lo,hi-lo) for w in text.split(' ')]
    return ' '.join(w for w,_,_ in out),out


class Stage1:                                      # port of SpeechTextNormalizer (stage 1)
    CAP='A-ZÇĞİÖŞÜ'
    @staticmethod
    def clock(m):
        h,n=int(m[1]),int(m[2])
        if n==0: return 'sıfır sıfır' if h==0 else str(h)
        return f'{h} sıfır {n}' if n<10 else f'{h} {n}'
    RULES=[(r'\b([01]?[0-9]|2[0-3])\.([0-5][0-9])\b',lambda m:Stage1.clock(m)),(r'(?<=[0-9])\.(?=\s*$)',''),
     (rf'(?<=[0-9])\.(?=\s+[{CAP}])(?!\s+FC\b)',','),(r'\bUV\b','ultraviyole'),(r'\bMGM\b','Meteoroloji'),
     (r'\b[Kk]ar(?=\s+(?:ihtimali|bekleniyor|beklenen|beklendiği|var|başlaması|olabilir|ara|bilgisi|değerleri|ise|ve\s+rüzgâr)\b)',lambda m:m[0]+' yağışı'),
     (r'\b[Kk]ar(?=\s+gösteriyor\b)',lambda m:m[0]+' örtüsü'),(r'\bkarlı\b|\bKarlı\b(?![^.,!?]*(?:, ben Pofuduk!|, merhaba!| selam gönderdi!| seni çok seviyor!))',lambda m:m[0][:3]+' yağışlı'),
     (r'−(?=[0-9])','eksi '),(r'−(?![0-9])','eksi'),(r'\bhPa\b','hektopaskal'),(r'\bJ/kg\b','jul bölü kilogram'),(r'\bm/s\b','metre bölü saniye'),
     (r'\bθe\b','teta e'),('⁻⁵',' üzeri eksi 5'),(r'\bs⁻¹','bölü saniye'),('×','çarpı'),('≈','yaklaşık'),('√','karekök '),('Δ','delta ')]
    def __init__(self,sentence):
        found=[]
        for p,r in self.RULES:
            for m in re.finditer(p,sentence):
                if any(a<m.end() and m.start()<b for a,b,_ in found): continue
                found.append((m.start(),m.end(),r(m) if callable(r) else r))
        self.subtitle=sentence; self.text=''; self.done=[]; at=0
        for a,b,r in sorted(found):
            self.text+=sentence[at:a]; self.done.append((a,b-a,len(self.text),len(r))); self.text+=r; at=b
        self.text+=sentence[at:]
    def range(self,a,n):
        delta=0
        for sa,sn,pa,pn in self.done:
            if a<pa: break
            if a<pa+pn: return sa,sn
            delta=sa+sn-(pa+pn)
        x=max(0,a+delta); return x,min(n,max(0,len(self.subtitle)-x))


LETTERS=" !\"%&'(),-./:;?abcdefghijklmnopqrstuvwxyzçöüğış"
def problems(sentence,text,words):                 # the promises both ports keep
    bad=[c for c in text if c not in LETTERS]
    if bad: yield f'letters {bad}'
    if not text: return
    if text.rstrip('"\')')[-1:] not in ('.','!','?'): yield 'no end'
    if '  ' in text or text!=text.strip(): yield 'spaces'
    if text.split(' ')!=[w for w,_,_ in words] or not all(any(isl(c) for c in w) for w,_,_ in words): yield 'words'
    if any(a<0 or n<1 or a+n>len(sentence) for _,a,n in words): yield 'range'

if __name__=='__main__':
    here=pathlib.Path(__file__).parent/'golden'; cases=[]
    pairs=[l.split(' → ') for l in (here/'spoken-pairs.txt').read_text('utf-8').splitlines() if l]
    for a,b in pairs:
        text,words=spoken(a,Stage1); b=b if b.rstrip('"\')')[-1:] in ('.','!','?') else b+'.'
        assert text==b,(a,text,b)
        cases.append((a,text,words))
    # Mixed-up pieces of the pairs: the ports must agree on nonsense too.
    rng=random.Random(23); bits=[x for a,_ in pairs for x in re.findall(r'\s+|[^\s\w]|\w+',a)]+list('.,:;!?-–—−%°\'"()/=+& ')
    for _ in range(400):
        a=''.join(rng.choice(bits) for _ in range(rng.randint(3,14))); text,words=spoken(a,Stage1); cases.append((a,text,words))
    for a,text,words in cases: assert not list(problems(a,text,words)),(a,text,list(problems(a,text,words)))
    rows=[dict(sentence=a,text=t,words=[[x,n] for _,x,n in w]) for a,t,w in cases]
    (here/'spoken-cases.json').write_text('[\n'+',\n'.join(json.dumps(r,ensure_ascii=False,separators=(',',':')) for r in rows)+'\n]\n','utf-8',newline='\n')
    print(len(pairs),'pairs right,',len(rows),'cases written')
