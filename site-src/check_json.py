import json,re,sys
import os
S=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','site')
C=['en','el','es','pt-BR','fr','de','it','nl','ru','ja','zh-Hans','ko','tr','pl','id']
d={c:json.load(open(f'{S}/i18n/{c}.json',encoding='utf-8')) for c in C}
en=d['en']; bad=0
def tags(s): return sorted(re.findall(r'<(/?\w+)',s))
def hrefs(s): return sorted(re.findall(r'href="([^"]+)"',s))
def codes(s): return sorted(re.findall(r'<code>(.*?)</code>',s))
for c in C:
    if list(d[c].keys())!=list(en.keys()): print(c,'KEY MISMATCH',set(en)^set(d[c])); bad+=1
    exp = c not in ('en','el')
    if d[c]['machineTranslated']!=exp: print(c,'machineTranslated flag wrong'); bad+=1
    for k in en:
        if isinstance(en[k],bool): continue
        if not isinstance(d[c][k],str) or not d[c][k].strip(): print(c,k,'empty'); bad+=1; continue
        if tags(en[k])!=tags(d[c][k]): print(c,k,'tag mismatch',tags(en[k]),tags(d[c][k])); bad+=1
        if hrefs(en[k])!=hrefs(d[c][k]): print(c,k,'href mismatch'); bad+=1
        if codes(en[k])!=codes(d[c][k]) and k!='how.3.d': 
            # code contents must be identical
            print(c,k,'code mismatch',codes(en[k]),codes(d[c][k])); bad+=1
print('files',len(C),'keys',len(en),'problems',bad)
