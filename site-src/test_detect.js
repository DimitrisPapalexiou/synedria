const fs=require('fs');
const html=fs.readFileSync(require('path').join(__dirname,'..','site','index.html'),'utf8');
const code=html.split('/*DETECT-START*/')[1].split('/*DETECT-END*/')[0];
const SUP=["en","el","es","pt-BR","fr","de","it","nl","ru","ja","zh-Hans","ko","tr","pl","id"];
const {pickLang,exactLang}=new Function(code+';return {pickLang:pickLang,exactLang:exactLang};')();
const cases=[[['el-GR'],'el'],[['pt-PT','en'],'pt-BR'],[['zh-CN'],'zh-Hans'],[['es-MX'],'es'],[['xx'],'en'],[['pt-br'],'pt-BR'],[['zh-Hans-CN'],'zh-Hans'],[['xx','de-AT'],'de'],[[],'en'],[['ja'],'ja'],[['en-US','el'],'en'],[['in'],'id'],[['ko-KR'],'ko']];
let bad=0;
for(const [l,e] of cases){const g=pickLang(l,SUP);const ok=g===e;if(!ok)bad++;console.log(ok?'PASS':'FAIL',JSON.stringify(l),'->',g,'(expected',e+')');}
console.log('exactLang(JA)=',exactLang('JA',SUP),' exactLang(xx)=',exactLang('xx',SUP));
process.exit(bad?1:0);
