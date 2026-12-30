import { mkdir, writeFile, readFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';

const KEY = (process.env.NEIS_API_KEY || '').trim();
const OFFICE = process.env.NEIS_OFFICE_CODE || 'B10';
const OUT = 'strategy/education-intelligence/data/latest.json';
const now = new Date();
const iso = now.toISOString();

const safeNum = v => {
  const n = Number(String(v ?? '').replace(/[^0-9.-]/g,''));
  return Number.isFinite(n) ? n : null;
};
const pick = (o, keys) => keys.map(k=>o?.[k]).find(v=>v!==undefined && v!==null && String(v).trim()!=='') ?? null;
const rowsFrom = (payload, name) => {
  const section = payload?.[name];
  if (!Array.isArray(section)) return [];
  const rowBlock = section.find(x => Array.isArray(x?.row));
  return rowBlock?.row || [];
};
const normalizeAcademy = r => ({
  officeCode: pick(r,['ATPT_OFCDC_SC_CODE']),
  officeName: pick(r,['ATPT_OFCDC_SC_NM']),
  academyName: pick(r,['ACA_NM','ACA_INSTI_NM']) || '미상',
  academyType: pick(r,['ACA_INSTI_SC_NM','ACA_SC_NM']),
  status: pick(r,['REG_STTUS_NM','REG_STTUS']),
  field: pick(r,['LE_ORD_NM','REALM_SC_NM']),
  course: pick(r,['LE_CRSE_NM','CRSE_CLASS_NM','CRSE_NM']),
  capacity: safeNum(pick(r,['TOFOR_SMTOT','CAPA_PSN_CNT'])),
  tuition: safeNum(pick(r,['TUT_FEE','REAL_TUT_FEE'])),
  address: pick(r,['FA_RDNMA','ROAD_NM_ADDR','ACA_RDNMA','ACA_ADRES']),
  adminZone: pick(r,['ADMST_ZONE_NM','ADMST_ZONE'])
});
const hash = value => createHash('sha256').update(value).digest('hex');

async function fetchPage(page, size) {
  const u = new URL('https://open.neis.go.kr/hub/acaInsTiInfo');
  u.searchParams.set('KEY', KEY);
  u.searchParams.set('Type','json');
  u.searchParams.set('pIndex', String(page));
  u.searchParams.set('pSize', String(size));
  u.searchParams.set('ATPT_OFCDC_SC_CODE', OFFICE);
  const r = await fetch(u, {headers:{'user-agent':'STARGATE-DataVault/0.1'}});
  if (!r.ok) throw new Error('NEIS HTTP '+r.status);
  return r.json();
}
async function main(){
  await mkdir('strategy/education-intelligence/data/archive',{recursive:true});
  if (!KEY) {
    const payload = {
      mode:'setup', source:'NEIS_ACADEMY', generatedAt:iso,
      message:'NEIS_API_KEY GitHub Actions secret을 등록하면 실데이터 수집이 시작됩니다.',
      metrics:{academyCount:null,mathCount:null,englishCount:null,gangnamCount:null},
      records:[], dataQuality:{status:'SETUP',received:0,duplicates:0}
    };
    await writeFile(OUT, JSON.stringify(payload,null,2)+'\n');
    console.log('NEIS_API_KEY missing: wrote setup snapshot.');
    return;
  }
  const pageSize = 1000;
  let all = [];
  for (let page=1; page<=20; page++) {
    const payload = await fetchPage(page,pageSize);
    const rows = rowsFrom(payload,'acaInsTiInfo');
    if (!rows.length) break;
    all.push(...rows.map(normalizeAcademy));
    if (rows.length < pageSize) break;
  }
  const unique = [...new Map(all.map((r,i)=>[
    hash([r.officeCode,r.academyName,r.address,r.course].join('|')) || String(i), r
  ])).values()];
  const gangnam = unique.filter(r => String(r.address||'').includes('강남구'));
  const math = gangnam.filter(r => /수학/.test(String(r.course||'')+' '+String(r.field||'')));
  const english = gangnam.filter(r => /영어/.test(String(r.course||'')+' '+String(r.field||'')));
  const payload = {
    mode:'live', source:'NEIS_ACADEMY', generatedAt:iso, officeCode:OFFICE,
    metrics:{academyCount:unique.length,gangnamCount:gangnam.length,mathCount:math.length,englishCount:english.length},
    records: gangnam.slice(0,100).map(r=>({academyName:r.academyName,course:r.course,field:r.field,adminZone:r.adminZone,address:r.address,status:r.status})),
    dataQuality:{status:'LIVE',received:all.length,unique:unique.length,duplicates:all.length-unique.length},
    provenance:{endpoint:'https://open.neis.go.kr/hub/acaInsTiInfo',publicFieldsOnly:true}
  };
  const text = JSON.stringify(payload,null,2)+'\n';
  await writeFile(OUT,text);
  await writeFile('strategy/education-intelligence/data/archive/'+iso.slice(0,10)+'.json',text);
  console.log('NEIS snapshot', payload.metrics);
}
main().catch(async e=>{
  console.error(e);
  try {
    const prev = await readFile(OUT,'utf8');
    console.log('Keeping previous snapshot:', JSON.parse(prev).generatedAt);
  } catch {}
  process.exit(1);
});
