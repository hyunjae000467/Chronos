(() => {
  if (window.__jinhakLocalCollector) return;
  window.__jinhakLocalCollector = true;

  const txt = node => (node?.innerText || node?.textContent || '').replace(/\s+/g, ' ').trim();
  const all = selector => [...document.querySelectorAll(selector)];
  const value = node => {
    if (!node) return '';
    const hidden = node.matches?.('.digitalT,.digitalM')
      ? node.querySelector('[class*="opacity-0"]')
      : node.querySelector('.digitalT [class*="opacity-0"],.digitalM [class*="opacity-0"],[class*="opacity-0"]');
    return txt(hidden) || txt(node);
  };
  const digits = s => {
    const m = String(s).replace(/,/g, '').match(/-?\d+(?:\.\d+)?/);
    return m ? Number(m[0]) : null;
  };
  function scoreInfo(node) {
    if (!node) return { score: null, scoreRaw: '', scoreEncoding: '' };
    const hidden = [...node.querySelectorAll('[class*="opacity-0"]')]
      .map(txt).find(s => /\d/.test(s));
    const raw = txt(node);
    if (hidden) return { score: digits(hidden), scoreRaw: hidden, scoreEncoding: 'hidden-text' };
    const marks = [...node.querySelectorAll('em')].map(el => el.parentElement?.className || '').filter(Boolean);
    return { score: null, scoreRaw: raw, scoreEncoding: marks.length ? `unmapped:${marks.join('|')}` : 'unreadable' };
  }

  function summaryItem(label) {
    return all('li').filter(li => txt(li).includes(label))
      .sort((a, b) => txt(a).length - txt(b).length)[0] || null;
  }
  function summaryNumber(label) {
    const item = summaryItem(label);
    if (!item) return '';
    const score = item.querySelector('.digitalT.ready,.digitalM.ready');
    if (score) return value(score);
    const bold = [...item.querySelectorAll('b')].find(el => /\d/.test(txt(el)));
    return txt(bold);
  }
  function summaryGap(label) {
    const item = summaryItem(label);
    if (!item) return '';
    const diff = allWithin(item, 'span').map(txt).find(t => /(상승|하락)/.test(t) && /\d/.test(t));
    return diff || '';
  }
  function allWithin(root, selector) { return [...root.querySelectorAll(selector)]; }
  function pageNames() {
    const universityNode = all('span').filter(el => /^.+대(?:학교|\([^)]*\))$/.test(txt(el)))
      .sort((a, b) => txt(a).length - txt(b).length);
    const school = universityNode.find(el => txt(el).includes('한양대')) || universityNode[0];
    let university = txt(school);
    let department = '';
    if (school) {
      let parent = school.parentElement;
      for (let depth = 0; parent && depth < 5 && !department; depth++, parent = parent.parentElement) {
        const candidates = [...parent.children].map(txt).filter(t => t && t !== university && !/^가$/.test(t));
        department = candidates.find(t => !t.includes(university) && t.length < 60) || '';
      }
    }
    if (!department) {
      const heading = all('h1,h2,h3').map(txt).find(t => t && !t.includes('합격예측')) || '';
      department = heading;
    }
    return { university, department };
  }
  function historicalResults() {
    const table = all('table').find(t => {
      const h = txt(t.querySelector('thead') || t.querySelector('tr'));
      return h.includes('2026') && h.includes('2025') && h.includes('2024');
    });
    const row = table?.querySelector('tbody tr');
    const cells = row ? [...row.querySelectorAll('th,td')] : [];
    return { lastYearResult: txt(cells[1]), twoYearsAgoResult: txt(cells[2]), threeYearsAgoResult: txt(cells[3]) };
  }
  function reportData() {
    const names = pageNames();
    const applicantCountLabel = all('p').find(p => txt(p) === '모의지원자수');
    const applicantCount = txt(applicantCountLabel?.parentElement?.querySelector('b'));
    const stability = all('b').find(b => /^\d+\s*칸$/.test(txt(b)));
    const result = all('b').find(b => /^(최초합격|추가합격|추합|불합격)$/.test(txt(b)));
    const history = historicalResults();
    const report = {
      capturedAt: new Date().toISOString(),
      url: location.href,
      title: document.title,
      university: names.university, department: names.department,
      battery: txt(stability),
      myScore: summaryNumber('내 점수'),
      myRank: summaryNumber('내 등수/분석대상자수'),
      firstCut: summaryNumber('최초 합격예상컷'), firstGap: summaryGap('최초 합격예상컷'),
      finalCut: summaryNumber('최종 합격예상컷'), finalGap: summaryGap('최종 합격예상컷'),
      result: txt(result),
      ...history,
      applicantCount, applicants: [], distributionGroups: [],
      extractionNotes: []
    };
    if (!report.university || !report.department) report.extractionNotes.push('대학 또는 학과명을 화면 제목에서 완전히 읽지 못했습니다.');
    for (const field of ['battery','myScore','myRank','firstCut','finalCut','result','applicantCount']) {
      if (!report[field]) report.extractionNotes.push(`${field} 값을 페이지에서 찾지 못했습니다.`);
    }
    return report;
  }

  const delay = ms => new Promise(resolve => setTimeout(resolve, ms));
  function distributionButtons() {
    return all('button').filter(b => /^\s*\d+\s*등\s*~\s*\d+\s*등/.test(txt(b)) && !b.disabled);
  }
  function applicantTable() {
    const heading = all('p').find(p => txt(p) === '분석대상자 상세정보');
    if (heading?.nextElementSibling?.matches('[role="table"]')) return heading.nextElementSibling;
    return all('[role="table"]').find(t => t.previousElementSibling?.textContent?.includes('분석대상자 상세정보')) || null;
  }
  function readStudents(table = applicantTable()) {
    if (!table) return [];
    return [...table.querySelectorAll('[role="row"]')].map(row => {
      const cells = [...row.querySelectorAll(':scope > [role="cell"]')];
      if (cells.length < 3) return null;
      const rankText = txt(cells[0]);
      if (!/\d+\s*등/.test(rankText)) return null;
      const battery = txt(cells[1]);
      const scoreEl = cells[2].querySelector('.digitalT.ready,.digitalM.ready') || cells[2];
      return { rank: rankText, battery, ...scoreInfo(scoreEl) };
    }).filter(Boolean);
  }
  async function readVisibleGroup(table, sampleCount, expectedFirst) {
    const scroller = table.querySelector('.overflow-y-auto') || table.querySelector('[role="rowgroup"]')?.parentElement;
    const originalTop = scroller?.scrollTop || 0;
    const seen = new Map();
    if (scroller) scroller.scrollTop = 0;
    await delay(180);
    for (let step = 0; step < 40; step++) {
      for (const student of readStudents(table)) {
        const rank = digits(student.rank);
        if (rank != null) seen.set(rank, { ...student, rank });
      }
      if (!scroller || scroller.scrollHeight <= scroller.clientHeight + 2 || scroller.scrollTop + scroller.clientHeight >= scroller.scrollHeight - 2) break;
      const oldTop = scroller.scrollTop;
      scroller.scrollTop = Math.min(oldTop + Math.max(180, scroller.clientHeight * 0.7), scroller.scrollHeight);
      await delay(120);
      if (scroller.scrollTop === oldTop) break;
    }
    if (scroller) scroller.scrollTop = originalTop;
    const students = [...seen.values()].sort((a, b) => a.rank - b.rank);
    if (students.length < sampleCount) {
      reportNote(`등수 ${expectedFirst} 구간: ${sampleCount}명 중 ${students.length}명만 읽었습니다.`);
    }
    return students;
  }
  let currentReport = null;
  function reportNote(note) { currentReport?.extractionNotes.push(note); }
  async function collectDistribution(report) {
    currentReport = report;
    const buttons = distributionButtons();
    const table = applicantTable();
    if (!buttons.length || !table) {
      report.extractionNotes.push(`분포 탭 또는 '분석대상자 상세정보' 표를 찾지 못했습니다 (탭 ${buttons.length}개, 표 ${table ? 1 : 0}개).`);
      currentReport = null;
      return;
    }
    const originalActive = buttons.find(b => /bg-blue-50|text-blue-800/.test(b.className)) || buttons[0];
    const seen = new Map();
    for (let i = 0; i < buttons.length; i++) {
      const btn = distributionButtons()[i];
      if (!btn) continue;
      const label = txt(btn);
      const range = label.match(/(\d+)\s*등\s*~\s*(\d+)\s*등/);
      if (!range) continue;
      const first = Number(range[1]);
      const last = Number(range[2]);
      const sampleCount = digits(label.match(/(\d+)\s*명/)?.[1]) ?? (last - first + 1);
      btn.click();
      const scroller = table.querySelector('.overflow-y-auto') || table.querySelector('[role="rowgroup"]')?.parentElement;
      if (scroller) scroller.scrollTop = 0;
      for (let wait = 0; wait < 30; wait++) {
        await delay(120);
        const firstRank = digits(readStudents(table)[0]?.rank);
        if (firstRank === first) break;
      }
      const applicants = await readVisibleGroup(table, sampleCount, first);
      const group = { groupIndex: i + 1, rankRange: `${first}-${last}`, sampleCount, applicants };
      report.distributionGroups.push(group);
      for (const student of applicants) {
        seen.set(student.rank, student);
      }
    }
    originalActive?.click();
    report.applicants = [...seen.values()].sort((a, b) => a.rank - b.rank);
    if (report.applicants.some(a => a.score == null)) {
      report.extractionNotes.push('일부 학생 점수에 숨김 숫자가 없어 DigitalT/DigitalM 원시 표시를 함께 저장했습니다.');
    }
    currentReport = null;
  }

  function download(name, contents, type) {
    const blob = new Blob([contents], { type });
    const link = document.createElement('a');
    link.href = URL.createObjectURL(blob);
    link.download = name;
    link.click();
    setTimeout(() => URL.revokeObjectURL(link.href), 2000);
  }
  const csvCell = value => `"${String(value ?? '').replace(/"/g, '""')}"`;
  function fileStamp() {
    return new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Seoul' }).format(new Date());
  }
  function safeFilePart(value) {
    return String(value || '').replace(/[\\/:*?"<>|]/g, '-').replace(/\s+/g, '_').slice(0, 70);
  }
  function exportCsv(report) {
    const columns = [
      ['rank','학생 등수'], ['battery','학생 칸 수'], ['score','학생 점수'],
      ['scoreRaw','점수 원시값'], ['scoreEncoding','점수 읽기 방식'],
      ['university','대학'], ['department','학과'], ['capturedAt','수집 시각'],
      ['myRank','내 등수 / 분석대상자'], ['myScore','내 점수'], ['batterySummary','내 칸 수'],
      ['firstCut','최초 합격 예상 컷'], ['firstGap','최초 컷과 내 점수 차이'],
      ['finalCut','최종 합격 예상 컷'], ['finalGap','최종 컷과 내 점수 차이'],
      ['result','예측 결과'], ['lastYearResult','작년 칸 수 기준 결과'],
      ['twoYearsAgoResult','재작년 칸 수 기준 결과'], ['threeYearsAgoResult','재재작년 칸 수 기준 결과'],
      ['applicantCount','모의지원자 수']
    ];
    const rows = report.applicants.length ? report.applicants : [null];
    const lines = [columns.map(([, label]) => csvCell(label)).join(',')];
    for (const student of rows) lines.push([
      student?.rank,student?.battery,student?.score,student?.scoreRaw,student?.scoreEncoding,
      report.university,report.department,report.capturedAt,report.myRank,report.myScore,report.battery,
      report.firstCut,report.firstGap,report.finalCut,report.finalGap,report.result,
      report.lastYearResult,report.twoYearsAgoResult,report.threeYearsAgoResult,report.applicantCount
    ].map(csvCell).join(','));
    const stem = `jinhak-${safeFilePart(report.university)}-${safeFilePart(report.department)}-${fileStamp()}`;
    download(`${stem}.csv`, '\ufeff' + lines.join('\r\n'), 'text/csv;charset=utf-8');
  }

  function mount() {
    if (document.getElementById('jinhak-local-save')) return;
    const button = document.createElement('button');
    button.id = 'jinhak-local-save';
    button.textContent = '리포트 로컬 저장';
    button.style.cssText = 'position:fixed;z-index:2147483647;right:18px;bottom:18px;padding:12px 16px;border:0;border-radius:10px;background:#1769aa;color:#fff;font:700 14px sans-serif;box-shadow:0 3px 14px #0004;cursor:pointer';
    button.addEventListener('click', async () => {
      button.disabled = true;
      button.textContent = '분포 수집 중…';
      try {
        const report = reportData();
        await collectDistribution(report);
        const stem = `jinhak-${safeFilePart(report.university)}-${safeFilePart(report.department)}-${fileStamp()}`;
        download(`${stem}.json`, JSON.stringify(report, null, 2), 'application/json;charset=utf-8');
        exportCsv(report);
        button.textContent = 'JSON · CSV 저장 완료';
      } catch (error) {
        console.error('[Jinhak collector]', error);
        button.textContent = `저장 실패: ${error.message}`;
      } finally {
        setTimeout(() => { button.disabled = false; button.textContent = '리포트 로컬 저장'; }, 4000);
      }
    });
    document.body.appendChild(button);
  }
  mount();
  new MutationObserver(mount).observe(document.documentElement, { childList: true, subtree: true });
})();
