/* 바이,헬로. 공통 설정 · DB 호출 */
window.BH = {
  db: {
    url: 'https://dvlrzbckneucpvlacdll.supabase.co',
    key: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImR2bHJ6YmNrbmV1Y3B2bGFjZGxsIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzQ5ODE0OTUsImV4cCI6MjA5MDU1NzQ5NX0.ofzGfyjndiT-FAIcG9TCFtUSXsagTBYOnhsP91vx0sE'
  },
  instagram: 'https://instagram.com/jamie_journeyer',
  statusLabel: { soon: '준비 중', open: '모집 중', closed: '모집 마감', done: '종료', hidden: '숨김' }
};

/* Supabase RPC — 로그인 세션을 쓰지 않으므로 다른 앱과 섞이지 않음 */
BH.rpc = async (fn, args = {}) => {
  const r = await fetch(`${BH.db.url}/rest/v1/rpc/${fn}`, {
    method: 'POST',
    headers: { apikey: BH.db.key, Authorization: 'Bearer ' + BH.db.key, 'Content-Type': 'application/json' },
    body: JSON.stringify(args)
  });
  const t = await r.text(), b = t ? JSON.parse(t) : null;
  if (!r.ok) throw new Error((b && (b.message || b.hint)) || '요청 실패');
  return b;
};

/* DB 준비 전 미리보기용 (setup.sql 기록과 같은 내용) */
BH.demo = [
  { id: 'demo9', no: 9, title: '2026 연말회고', kind: '연말회고', status: 'soon', summary: '아홉 번째 바이,헬로. 준비 중입니다.', program: [], photos: [], taken: 0 },
  { id: 'd8', no: 8, title: '2025 연말회고', kind: '연말회고', starts_on: '2025-12-20', time_text: '13:00~17:00', place: '벤슨크리머리 본점(압구정로데오)', status: 'done', summary: '12개월의 시간을 비유로 점검하고, 올해의 키워드와 상을 나눴습니다.', photos: [] },
  { id: 'd7', no: 7, title: '2024 새해결심', kind: '신년계획', starts_on: '2024-02-23', place: '피어스(성수)', status: 'done', summary: '새해의 결심을 말로 꺼내고 서로 응원했습니다.', photos: [] },
  { id: 'd6', no: 6, title: '2023 연말회고', kind: '연말회고', starts_on: '2023-12-30', place: 'MOIM(왕십리)', status: 'done', summary: '두 번째 연말회고.', photos: [] },
  { id: 'd5', no: 5, title: '2023 상반기 회고 & 하반기 계획', kind: '반기회고', starts_on: '2023-07-01', time_text: '13:00~18:00', place: 'DDP 디자인랩', status: 'done', summary: '다섯 시간 동안 상반기를 보내고 하반기를 맞이했습니다.', photos: [] },
  { id: 'd4', no: 4, title: '2023 1분기 회고', kind: '분기회고', starts_on: '2023-03-30', time_text: '13:30~16:30', place: '서울주얼리지원센터 스페이스42', status: 'done', summary: '회고를 꾸준히 하면 무엇이 달라질까, 석 달 만에 다시 돌아봤습니다.', photos: [] },
  { id: 'd3', no: 3, title: '바이,헬로. 밋업', kind: '밋업', starts_on: '2023-02-25', time_text: '19:00~22:00', place: '아니마 아니무스(건대)', status: 'done', summary: '그동안 함께한 참여자들이 다시 모인 밤.', photos: [] },
  { id: 'd2', no: 2, title: '2023 새해계획', kind: '신년계획', starts_on: '2023-01-15', time_text: '3개 반 · 2시간 30분', place: '파이키(서순라길)', status: 'done', summary: '돌아본 다음에는 계획을. 목표 세우기 고민을 함께 나눴습니다.', photos: [] },
  { id: 'd1', no: 1, title: '2022 연말회고', kind: '연말회고', starts_on: '2022-12-28', time_text: '3개 반 · 2시간 30분', place: '파이키(서순라길) · 폴루이트(종각)', status: 'done', summary: '바이,헬로.의 첫 모임. 한 해를 돌아보는 대화로 시작했습니다.', photos: [] }
];

BH.events = async () => {
  try { return await BH.rpc('bh_public_events'); }
  catch (e) { console.warn('DB 미연결 — 미리보기 데이터 사용', e.message); BH.isDemo = true; return BH.demo; }
};

BH.esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
BH.date = d => {
  if (!d) return '';
  const t = new Date(d + 'T00:00:00');
  return `${t.getFullYear()}.${String(t.getMonth() + 1).padStart(2, '0')}.${String(t.getDate()).padStart(2, '0')} (${'일월화수목금토'[t.getDay()]})`;
};
BH.won = n => (n ? Number(n).toLocaleString() + '원' : '무료');
