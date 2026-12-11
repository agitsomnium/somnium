const date = '2026-12-29';
const choices = {yes:'찬성', no:'반대', defer:'보류'};

export function board({access, rpc, reader}) {
  const $ = id => document.getElementById(id);
  const form = $('board-response');
  const status = $('board-status');
  let identity = '';
  let report = '';
  function clear() {
    identity = '';
    report = '';
    form.reset();
    form.hidden = true;
    $('board-open').hidden = true;
    $('board-results-button').hidden = true;
    $('board-results').replaceChildren();
    $('board-login').hidden = !!access().userId;
    status.textContent = access().userId ? '등록이 승인된 이사·간사와 대표가 열람할 수 있습니다.' : '열람하려면 로그인해 주세요.';
  }
  function current(key) {
    const a = access();
    return a.canReadReports && key === JSON.stringify([a.userId,a.epoch]);
  }
  async function load() {
    const a = access();
    if (!a.canReadReports) { clear(); return; }
    const key = JSON.stringify([a.userId,a.epoch]);
    if (identity === key) return;
    try {
      const data = await rpc('board_material',{p_date:date});
      if (!current(key)) return;
      if (!data?.report_html) { clear(); status.textContent = '등록된 이사회 자료가 없습니다.'; return; }
      identity = key;
      report = data.report_html;
      $('board-login').hidden = true;
      $('board-open').hidden = false;
      $('board-results-button').hidden = !a.admin;
      form.hidden = !data.can_vote;
      const response = data.my_response;
      form.elements.opinion.value = response?.opinion || '';
      form.elements.staff.value = response?.vote_staff || '';
      form.elements.transition.value = response?.vote_transition || '';
      status.textContent = response ? '저장된 제출 내용을 불러왔습니다.' : '2026년 12월 29일 이사회 자료입니다.';
    } catch (error) {
      if (current(key)) status.textContent = error.message;
    }
  }
  $('board-open').onclick = () => {
    if (report && current(identity)) reader(report,'12월 29일 이사회 자료');
  };
  form.onsubmit = async event => {
    event.preventDefault();
    const key = identity;
    if (!current(key) || form.hidden) return;
    const data = new FormData(form);
    const opinion = String(data.get('opinion')).trim();
    const staff = data.get('staff') || null;
    const transition = data.get('transition') || null;
    if (!opinion && !staff && !transition) {
      status.textContent = '의견이나 표결을 하나 이상 입력해 주세요.';
      return;
    }
    event.submitter.disabled = true;
    try {
      await rpc('board_submit',{p_date:date,p_opinion:opinion,p_staff:staff,p_transition:transition});
      if (current(key)) status.textContent = '저장했습니다. 다시 제출하면 본인의 응답이 갱신됩니다.';
    } catch (error) {
      if (current(key)) status.textContent = error.message;
    } finally {
      event.submitter.disabled = false;
    }
  };
  $('board-results-button').onclick = async event => {
    const key = identity, button = event.currentTarget;
    if (!current(key) || !access().admin) return;
    button.disabled = true;
    try {
      const rows = await rpc('board_results',{p_date:date});
      if (!current(key) || !access().admin) return;
      const output = $('board-results');
      output.replaceChildren();
      const summary = document.createElement('p');
      summary.textContent = '제출 ' + rows.length + '건';
      output.append(summary);
      for (const [label,field] of [['간사 연임','vote_staff'],['사업자·대표 전환 및 한빛누리 연계','vote_transition']]) {
        const line = document.createElement('p');
        line.textContent = label + ' · ' + Object.entries(choices).map(([code,name]) => name + ' ' + rows.filter(row => row[field] === code).length).join(' · ');
        output.append(line);
      }
      for (const row of rows) {
        const line = document.createElement('p');
        line.textContent = [row.name,choices[row.vote_staff] || '미표결',choices[row.vote_transition] || '미표결',row.opinion].filter(Boolean).join(' · ');
        output.append(line);
      }
    } catch (error) {
      if (current(key)) status.textContent = error.message;
    } finally { button.disabled = false; }
  };
  return {load,clear};
}
