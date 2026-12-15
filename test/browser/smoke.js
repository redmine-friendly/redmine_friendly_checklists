const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');

function env(name, fallback) {
  const v = process.env[name];
  if (v === undefined || v === '') {
    if (fallback === undefined) { console.error('missing env ' + name); process.exit(2); }
    return fallback;
  }
  return v;
}

const BASE = env('FCL_BASE').replace(/\/$/, '');
const PW = process.env.FCL_PASSWORD || fs.readFileSync(env('FCL_PASSWORD_FILE'), 'utf8').trim();
const PROJECT = env('FCL_PROJECT', 'fcl-smoke');
const PROJECT2_NAME = env('FCL_PROJECT2_NAME', 'smoke test 2');
const ISSUE = parseInt(env('FCL_ISSUE'), 10);
const ISSUE2 = parseInt(env('FCL_ISSUE2'), 10);
const LEGACY_ISSUE = process.env.FCL_LEGACY_ISSUE ? parseInt(process.env.FCL_LEGACY_ISSUE, 10) : null;
const SHOTS = path.join(__dirname, 'shots');
fs.mkdirSync(SHOTS, { recursive: true });
const only = process.argv[2] ? process.argv[2].split(',') : null;
const results = [];

async function login(browser, user) {
  const ctx = await browser.newContext({ viewport: { width: 1400, height: 1000 }, locale: 'cs-CZ' });
  const page = await ctx.newPage();
  page.setDefaultTimeout(15000);
  await page.goto(BASE + '/login');
  await page.evaluate(([u, pw]) => {
    document.getElementById('username').value = u;
    document.getElementById('password').value = pw;
  }, [user, PW]);
  await Promise.all([page.waitForNavigation(), page.evaluate(() => document.getElementById('username').form.submit())]);
  if (page.url().includes('/login')) throw new Error('login failed for ' + user);
  return { ctx, page };
}

const block = (p) => p.locator('#friendly-checklist');
const rows = (p) => p.locator('#friendly-checklist li.fcl-row');
const row = (p, text) => p.locator('#friendly-checklist li.fcl-row', { hasText: text }).first();
const assert = (cond, msg) => { if (!cond) throw new Error(msg); };
const addArea = (p) => p.locator('#friendly-checklist textarea.fcl-add');
const sectionBtn = (p) => p.locator('#friendly-checklist button.fcl-add-section');
const sectionRow = (p, text) => p.locator('#friendly-checklist li.fcl-row--section', { hasText: text });
const itemRow = (p, text) => p.locator('#friendly-checklist li.fcl-row:not(.fcl-row--section)', { hasText: text });

async function waitIdle(p) {
  await p.waitForLoadState('networkidle').catch(() => {});
  await p.waitForTimeout(300);
}

async function add(p, text) {
  const area = p.locator('#friendly-checklist textarea.fcl-add');
  await area.click();
  await area.fill(text);
  await area.press('Enter');
  await waitIdle(p);
}

async function toggle(p, text) {
  const resp = p.waitForResponse((x) => x.url().includes('/toggle'));
  await row(p, text).locator('input.fcl-check').click();
  await resp;
  await waitIdle(p);
}

async function setNotes(p, text) {
  await p.evaluate((txt) => {
    const u = document.getElementById('update');
    if (u) u.style.display = '';
    if (window.CKEDITOR && CKEDITOR.instances.issue_notes) {
      CKEDITOR.instances.issue_notes.setData(txt);
      CKEDITOR.instances.issue_notes.updateElement();
    }
    document.getElementById('issue_notes').value = txt;
  }, text);
}

async function submitIssueForm(p) {
  await Promise.all([p.waitForNavigation(), p.evaluate(() => {
    const f = document.getElementById('issue-form');
    (f.querySelector('input[type=submit][name=commit]') || f.querySelector('input[type=submit]')).click();
  })]);
}

async function historyText(p) {
  const h = p.locator('#history');
  return (await h.count()) ? h.innerText() : '';
}

async function shot(p, name) {
  await p.screenshot({ path: path.join(SHOTS, name + '.png') });
}

async function test(name, fn) {
  if (only && !only.some((o) => name.startsWith(o))) return;
  try {
    const note = await fn();
    results.push({ name, ok: true, note: note || '' });
    console.log('PASS', name, note || '');
  } catch (e) {
    results.push({ name, ok: false, note: String(e.message || e).split('\n')[0] });
    console.log('FAIL', name, String(e.message || e).split('\n')[0]);
  }
}

(async () => {
  const browser = await chromium.launch();
  const ed = await login(browser, 'fcl_editor');
  const p = ed.page;

  await test('01 empty block visible for editor', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    await block(p).waitFor();
    assert(await p.locator('#friendly-checklist textarea.fcl-add').count() === 1, 'no add field');
    await shot(p, '01-block');
  });

  await test('02 add item, section, #-references', async () => {
    await add(p, 'Objednat HW');
    assert(await row(p, 'Objednat HW').count() === 1, 'item missing');
    await add(p, '# Priprava');
    assert(await p.locator('#friendly-checklist li.fcl-row--section', { hasText: 'Priprava' }).count() === 1, 'section missing');
    await add(p, '#1234 zkontrolovat');
    assert(await p.locator('#friendly-checklist li.fcl-row:not(.fcl-row--section)', { hasText: '#1234 zkontrolovat' }).count() === 1, '#1234 not an item');
    await add(p, '#Nadpis');
    assert(await p.locator('#friendly-checklist li.fcl-row:not(.fcl-row--section)', { hasText: '#Nadpis' }).count() === 1, '#Nadpis not an item');
  });

  await test('03 paste 3-line list', async () => {
    const before = await rows(p).count();
    await add(p, 'Radek jedna\nRadek dva\nRadek tri');
    assert(await rows(p).count() - before === 3, 'expected +3 rows');
  });

  await test('04 tick persists, tooltip, hide-done label', async () => {
    await toggle(p, 'Objednat HW');
    await p.reload();
    await p.mouse.move(0, 0);
    const cb = row(p, 'Objednat HW').locator('input.fcl-check');
    assert(await cb.isChecked(), 'not checked after reload');
    const title = (await cb.getAttribute('title')) || '';
    assert(/FCL Editor/.test(title), 'tooltip without who/when: ' + title);
    const btn = p.locator('#friendly-checklist .fcl-hide-done');
    const l1 = (await btn.innerText()).trim();
    await btn.click();
    await p.waitForTimeout(200);
    const l2 = (await btn.innerText()).trim();
    const hidden = !(await row(p, 'Objednat HW').isVisible());
    await btn.click();
    assert(l1 !== l2 && hidden, `label ${l1} -> ${l2}, hidden=${hidden}`);
  });

  await test('05 untick within 5 min -> one journal, both rows', async () => {
    await toggle(p, 'Objednat HW');
    await p.reload();
    const journals = p.locator('#history .journal');
    const last = await journals.nth((await journals.count()) - 1).innerText();
    assert(/od\u0161krtnuto/.test(last) && /zru\u0161eno od\u0161krtnut\u00ed/.test(last), 'last journal: ' + last.replace(/\s+/g, ' ').slice(0, 200));
  });

  await test('06 inline edit Enter saves, Esc cancels', async () => {
    await row(p, 'Radek jedna').locator('.fcl-subject').click();
    await p.locator('#friendly-checklist input.fcl-edit').fill('Radek jedna upraveny');
    await p.locator('#friendly-checklist input.fcl-edit').press('Enter');
    await waitIdle(p);
    assert(await row(p, 'Radek jedna upraveny').count() === 1, 'edit not saved');
    await row(p, 'Radek dva').locator('.fcl-subject').click();
    await p.locator('#friendly-checklist input.fcl-edit').fill('NEULOZIT');
    await p.locator('#friendly-checklist input.fcl-edit').press('Escape');
    await waitIdle(p);
    assert(await row(p, 'NEULOZIT').count() === 0, 'Esc saved');
  });

  await test('07 assign (me first), inline due date, overdue, clear', async () => {
    const r = row(p, 'Radek dva');
    await r.hover();
    assert(await r.locator('button svg.fcl-icon').count() === 3, 'svg icons missing');
    await r.locator('button.fcl-assign').click();
    const first = (await p.locator('.fcl-pop li').nth(1).innerText()).trim();
    assert(/FCL Editor/.test(first), 'first person not me: ' + first);
    await p.locator('.fcl-pop li').nth(1).click();
    await waitIdle(p);
    const r2 = row(p, 'Radek dva');
    await r2.hover();
    await r2.locator('button.fcl-due').click();
    const di = p.locator('#friendly-checklist input.fcl-date-input');
    const ib = await di.boundingBox();
    const rb = await r2.boundingBox();
    assert(ib && rb && ib.y >= rb.y - 2 && ib.y + ib.height <= rb.y + rb.height + 4, 'date input not inside row');
    assert(/light/.test(await di.evaluate((e) => getComputedStyle(e).colorScheme)), 'not light color-scheme');
    await di.fill('2020-01-15');
    await waitIdle(p);
    assert(((await row(p, 'Radek dva').getAttribute('class')) || '').includes('fcl-row--overdue'), 'not overdue');
    const r3 = row(p, 'Radek dva');
    await r3.hover();
    await r3.locator('button.fcl-due').click();
    await p.locator('#friendly-checklist .fcl-due-edit button, #friendly-checklist .fcl-due-edit a').filter({ hasText: /Odebrat/ }).first().click();
    await waitIdle(p);
    assert(await row(p, 'Radek dva').locator('.fcl-date').count() === 0, 'date not cleared');
    await shot(p, '07-assign-due');
  });

  await test('08 drag and drop persists', async () => {
    const src = row(p, 'Radek tri');
    await src.hover();
    const hb = await src.locator('.fcl-handle').boundingBox();
    const tb = await rows(p).first().boundingBox();
    await p.mouse.move(hb.x + hb.width / 2, hb.y + hb.height / 2);
    await p.mouse.down();
    await p.mouse.move(hb.x + 5, hb.y - 10, { steps: 5 });
    await p.mouse.move(tb.x + 20, tb.y + 2, { steps: 15 });
    await p.mouse.up();
    await waitIdle(p);
    await p.reload();
    const first = (await rows(p).first().locator('.fcl-subject').innerText()).trim();
    assert(first === 'Radek tri', 'order not changed, first=' + first);
  });

  await test('09 delete item, history says smazano', async () => {
    const r = row(p, 'Radek jedna upraveny');
    await r.hover();
    await r.locator('button.fcl-delete').click();
    await waitIdle(p);
    assert(await row(p, 'Radek jedna upraveny').count() === 0, 'row still there');
    await p.reload();
    assert(/smaz\u00e1no/.test(await historyText(p)), 'history without smazano');
  });

  await test('10 stale edit form in other tab -> conflict', async () => {
    const b = await ed.ctx.newPage();
    await b.goto(`${BASE}/issues/${ISSUE}/edit`);
    await p.goto(`${BASE}/issues/${ISSUE}`);
    await toggle(p, 'Objednat HW');
    await setNotes(b, 'poznamka ze stareho formulare');
    await submitIssueForm(b);
    await b.waitForTimeout(3000);
    const body = await b.content();
    await b.close();
    assert(/class="conflict"|id="conflict"/.test(body), 'no conflict shown');
  });

  await test('10b same page tick then edit -> no conflict', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    await toggle(p, 'Radek tri');
    await setNotes(p, 'poznamka po odskrtnuti');
    await submitIssueForm(p);
    const body = await p.content();
    assert(!/class="conflict"/.test(body), 'conflict on same page');
    assert(/poznamka po odskrtnuti/.test(body), 'note not saved');
  });

  await test('11 new issue with checklist, no journal', async () => {
    await p.goto(`${BASE}/projects/${PROJECT}/issues/new`);
    const ea = p.locator('.fcl-editor textarea.fcl-editor-add');
    await ea.fill('# Kroky\nPrvni krok\nDruhy krok');
    await ea.press('Enter');
    await p.fill('#issue_subject', 'FCL smoke new issue');
    await Promise.all([p.waitForNavigation(), p.locator('#issue-form input[name=commit]').first().click()]);
    await block(p).waitFor();
    await p.waitForTimeout(500);
    const texts = (await rows(p).locator('.fcl-subject').allInnerTexts()).map((s) => s.trim().toLowerCase());
    assert(texts.join('|') === 'kroky|prvni krok|druhy krok', 'items: ' + texts.join('|'));
    assert(await p.locator('#history .journal').count() === 0, 'journal on creation');
  });

  await test('11b tracker/project change keeps editor items', async () => {
    await p.goto(`${BASE}/projects/${PROJECT}/issues/new`);
    const ea = p.locator('.fcl-editor textarea.fcl-editor-add');
    await ea.fill('Zustane po zmene');
    await ea.press('Enter');
    const opts = await p.locator('#issue_tracker_id option').evaluateAll((os) => os.map((o) => o.value));
    if (opts.length > 1) {
      const cur = await p.locator('#issue_tracker_id').inputValue();
      await p.selectOption('#issue_tracker_id', opts.find((v) => v !== cur));
      await waitIdle(p);
      await p.waitForTimeout(1000);
    }
    assert(/Zustane po zmene/.test(await p.locator('.fcl-editor .fcl-list').innerText()), 'lost after tracker change');
    if (await p.locator('#issue_project_id').count()) {
      const popts = await p.locator('#issue_project_id option').evaluateAll((os) => os.map((o) => ({ v: o.value, t: o.textContent })));
      const other = popts.find((o) => o.t.toLowerCase().includes(PROJECT2_NAME.toLowerCase()));
      if (other) {
        await p.selectOption('#issue_project_id', other.v);
        await waitIdle(p);
        await p.waitForTimeout(1000);
        assert(/Zustane po zmene/.test(await p.locator('.fcl-editor .fcl-list').innerText()), 'lost after project change');
      }
    }
  });

  await test('12 copy issue keeps texts, no duplicates', async () => {
    await p.goto(`${BASE}/issues/${ISSUE2}`);
    await add(p, 'b');
    await add(p, 'c');
    await add(p, '#1 a');
    const src = (await rows(p).locator('.fcl-subject').allInnerTexts()).map((s) => s.trim());
    await p.goto(`${BASE}/projects/${PROJECT}/issues/${ISSUE2}/copy`);
    await p.fill('#issue_subject', 'FCL smoke copy');
    await Promise.all([p.waitForNavigation(), p.locator('#issue-form input[name=commit]').first().click()]);
    await block(p).waitFor();
    await p.waitForTimeout(500);
    const texts = (await rows(p).locator('.fcl-subject').allInnerTexts()).map((s) => s.trim());
    assert(JSON.stringify(texts) === JSON.stringify(src), `copy ${texts.join('|')} vs ${src.join('|')}`);
  });

  await test('13 list column and filters', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    await add(p, 'Prirazena mne');
    const ar = row(p, 'Prirazena mne');
    await ar.hover();
    await ar.locator('button.fcl-assign').click();
    await p.locator('.fcl-pop li').nth(1).click();
    await waitIdle(p);
    await p.goto(`${BASE}/projects/${PROJECT}/issues?set_filter=1&f[]=status_id&op[status_id]=*&c[]=subject&c[]=friendly_checklist`);
    const t = (await p.locator(`tr#issue-${ISSUE} td.friendly_checklist`).innerText()).trim();
    assert(/\d+\/\d+/.test(t), 'column cell: ' + t);
    await p.goto(`${BASE}/projects/${PROJECT}/issues?set_filter=1&f[]=friendly_checklist&op[friendly_checklist]==&v[friendly_checklist][]=open&c[]=subject`);
    assert((await p.locator('tr.issue').evaluateAll((rs) => rs.map((r) => r.id))).includes(`issue-${ISSUE}`), 'open filter');
    await p.goto(`${BASE}/projects/${PROJECT}/issues?set_filter=1&f[]=friendly_checklist_assignee&op[friendly_checklist_assignee]==&v[friendly_checklist_assignee][]=me&f[]=status_id&op[status_id]=*&c[]=subject`);
    assert((await p.locator('tr.issue').evaluateAll((rs) => rs.map((r) => r.id))).includes(`issue-${ISSUE}`), 'assignee=me filter');
    return 'cell=' + t;
  });

  if (LEGACY_ISSUE) {
    await test('15 legacy history readable', async () => {
      await p.goto(`${BASE}/issues/${LEGACY_ISSUE}`);
      const h = await historyText(p);
      assert(!/"is_done"|\[\{"id"/.test(h), 'raw JSON in history');
    });
  }

  await test('17 double-click checkbox -> one toggle', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    const was = await row(p, 'Objednat HW').locator('input.fcl-check').isChecked();
    await row(p, 'Objednat HW').locator('input.fcl-check').dblclick();
    await waitIdle(p);
    await p.waitForTimeout(800);
    await p.reload();
    const now = await row(p, 'Objednat HW').locator('input.fcl-check').isChecked();
    assert(now !== was, `before ${was}, after ${now}`);
  });

  await test('18 offline add recovers', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    await ed.ctx.setOffline(true);
    const area = p.locator('#friendly-checklist textarea.fcl-add');
    await area.fill('Offline polozka');
    await area.press('Enter');
    await p.waitForTimeout(1500);
    const flash = (await p.locator('#friendly-checklist .fcl-flash').innerText().catch(() => '')).trim();
    const kept = await area.inputValue();
    await ed.ctx.setOffline(false);
    await area.press('Enter');
    await waitIdle(p);
    assert(flash.length > 0, 'no error flash');
    assert(kept === 'Offline polozka', 'text lost: ' + kept);
    assert(await row(p, 'Offline polozka').count() === 1, 'retry did not add');
  });

  await test('21 sectionSubject normalization', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    const input = ['Foo', '# Foo', '## Foo', 'A\nB', '#1234 oprava', '- x', '[ ] x', '#', '  #  ', '#Nadpis'];
    const out = await p.evaluate((xs) => xs.map(window.FriendlyChecklists.sectionSubject), input);
    const exp = ['Foo', 'Foo', 'Foo', 'A B', '#1234 oprava', '- x', '[ ] x', '', '', '#Nadpis'];
    assert(JSON.stringify(out) === JSON.stringify(exp), 'got ' + JSON.stringify(out));
  });

  await test('22 + Nadpis with text saves one section', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    await addArea(p).fill('Tlacitkem\nna dva radky');
    await sectionBtn(p).click();
    await waitIdle(p);
    assert(await sectionRow(p, 'Tlacitkem na dva radky').count() === 1, 'multi-line section missing');
    assert(await itemRow(p, 'na dva radky').count() === 0, 'second line became an item');
    await addArea(p).fill('#1234 jako nadpis');
    await sectionBtn(p).click();
    await waitIdle(p);
    assert(await sectionRow(p, '#1234 jako nadpis').count() === 1, '#1234 heading missing');
    await addArea(p).fill('- s pomlckou');
    await sectionBtn(p).click();
    await waitIdle(p);
    assert(await sectionRow(p, '- s pomlckou').count() === 1, 'dash heading missing');
    assert(await addArea(p).inputValue() === '', 'field not cleared');
    await shot(p, '22-section-button');
  });

  await test('23 heading mode: Enter saves, Esc and second click cancel, # only, offline', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    await sectionBtn(p).click();
    assert(await sectionBtn(p).getAttribute('aria-pressed') === 'true', 'button not pressed');
    assert(await addArea(p).evaluate((a) => a.classList.contains('fcl-add--section') && document.activeElement === a), 'field not in heading mode or not focused');
    await p.keyboard.type('Rezim nadpisu');
    await p.keyboard.press('Enter');
    await waitIdle(p);
    assert(await sectionRow(p, 'Rezim nadpisu').count() === 1, 'heading mode did not create section');
    assert(await sectionBtn(p).getAttribute('aria-pressed') === 'false', 'mode not reset after save');
    await sectionBtn(p).click();
    await p.keyboard.press('Escape');
    assert(await sectionBtn(p).getAttribute('aria-pressed') === 'false', 'Esc did not cancel');
    await sectionBtn(p).click();
    await sectionBtn(p).click();
    assert(await sectionBtn(p).getAttribute('aria-pressed') === 'false', 'second click did not cancel');
    const before = await rows(p).count();
    await addArea(p).fill('#');
    await sectionBtn(p).click();
    await waitIdle(p);
    assert(await rows(p).count() === before, '# only created a row');
    await p.keyboard.press('Escape');
    await addArea(p).fill('');
    await ed.ctx.setOffline(true);
    await sectionBtn(p).click();
    await p.keyboard.type('Offline nadpis');
    await p.keyboard.press('Enter');
    await p.waitForTimeout(1500);
    const kept = await addArea(p).inputValue();
    const pressed = await sectionBtn(p).getAttribute('aria-pressed');
    await ed.ctx.setOffline(false);
    assert(kept === 'Offline nadpis' && pressed === 'true', `after failure value=${kept} pressed=${pressed}`);
    await addArea(p).press('Enter');
    await waitIdle(p);
    assert(await sectionRow(p, 'Offline nadpis').count() === 1, 'retry did not create section');
  });

  await test('24 double-click + Nadpis -> one section', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    await addArea(p).fill('Dvojklik nadpis');
    await sectionBtn(p).dblclick();
    await waitIdle(p);
    await p.waitForTimeout(800);
    await p.reload();
    const n = await sectionRow(p, 'Dvojklik nadpis').count();
    assert(n === 1, 'sections: ' + n);
  });

  await test('25 draft and heading mode survive tick of another item', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    await add(p, 'Pro odskrtnuti');
    await sectionBtn(p).click();
    await addArea(p).fill('Rozepsany nadpis');
    await toggle(p, 'Pro odskrtnuti');
    assert(await addArea(p).inputValue() === 'Rozepsany nadpis', 'draft lost');
    assert(await sectionBtn(p).getAttribute('aria-pressed') === 'true', 'heading mode lost');
    await addArea(p).press('Enter');
    await waitIdle(p);
    assert(await sectionRow(p, 'Rozepsany nadpis').count() === 1, 'draft not saved as section');
  });

  await test('26 new issue: button with text, Tab+Space, heading mode, Esc', async () => {
    await p.goto(`${BASE}/projects/${PROJECT}/issues/new`);
    const ea = p.locator('.fcl-editor textarea.fcl-editor-add');
    const btn = p.locator('.fcl-editor button.fcl-add-section');
    const editorSections = () => p.locator('.fcl-editor .fcl-list li.fcl-row--section');
    await ea.fill('Sekce noveho ukolu');
    await btn.click();
    assert(await editorSections().count() === 1, 'click with text did not create section (blur race)');
    await ea.fill('Polozka pod sekci');
    await ea.press('Enter');
    await ea.fill('Tabem');
    await ea.press('Tab');
    await p.keyboard.press('Space');
    assert(await editorSections().count() === 2, 'Tab+Space did not create section');
    await btn.click();
    await p.keyboard.press('Escape');
    assert(await btn.getAttribute('aria-pressed') === 'false', 'Esc did not cancel in editor');
    await btn.click();
    await p.keyboard.type('Druha sekce');
    await p.fill('#issue_subject', 'FCL smoke new issue sections');
    await Promise.all([p.waitForNavigation(), p.locator('#issue-form input[name=commit]').first().click()]);
    await block(p).waitFor();
    await p.waitForTimeout(500);
    const sec = (await p.locator('#friendly-checklist li.fcl-row--section .fcl-subject').allInnerTexts()).map((s) => s.trim().toLowerCase());
    assert(sec.join('|') === 'sekce noveho ukolu|tabem|druha sekce', 'sections: ' + sec.join('|'));
    assert(await itemRow(p, 'Polozka pod sekci').count() === 1, 'item missing');
  });

  await test('27 double-click + Nadpis leaves heading mode off (block and new issue)', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    await addArea(p).fill('Dvojklik rezim');
    await sectionBtn(p).dblclick({ delay: 400 });
    await waitIdle(p);
    assert(await sectionBtn(p).getAttribute('aria-pressed') === 'false', 'block: heading mode on after double-click');
    await p.goto(`${BASE}/projects/${PROJECT}/issues/new`);
    const ea = p.locator('.fcl-editor textarea.fcl-editor-add');
    const btn = p.locator('.fcl-editor button.fcl-add-section');
    await ea.fill('Dvojklik editor');
    await btn.click({ clickCount: 2 });
    assert(await p.locator('.fcl-editor .fcl-list li.fcl-row--section').count() === 1, 'editor: sections');
    assert(await btn.getAttribute('aria-pressed') === 'false', 'editor: heading mode on after double-click');
  });

  await test('28 failed heading save keeps text when another action replaced the block', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    await add(p, 'Pro soubeh');
    await p.route(/\/checklist_items$/, async (route) => {
      if (route.request().method() !== 'POST') return route.continue();
      await new Promise((r) => setTimeout(r, 2000));
      await route.fulfill({ status: 500, contentType: 'text/plain', body: 'x' });
    });
    await addArea(p).fill('Nadpis pri chybe');
    await sectionBtn(p).click();
    await p.waitForTimeout(200);
    await toggle(p, 'Pro soubeh');
    await p.waitForTimeout(2500);
    await p.unroute(/\/checklist_items$/);
    const kept = await addArea(p).inputValue();
    const pressed = await sectionBtn(p).getAttribute('aria-pressed');
    assert(kept === 'Nadpis pri chybe' && pressed === 'true', `value=${kept} pressed=${pressed}`);
  });

  await test('29 + Nadpis click does not drop an inline subject edit', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    await add(p, 'Upravit pred nadpisem');
    await addArea(p).fill('Nadpis po editaci');
    await row(p, 'Upravit pred nadpisem').locator('.fcl-subject').click();
    await p.locator('#friendly-checklist input.fcl-edit').fill('Upraveno pred nadpisem');
    await sectionBtn(p).click();
    await waitIdle(p);
    await p.waitForTimeout(500);
    await p.reload();
    assert(await row(p, 'Upraveno pred nadpisem').count() === 1, 'inline edit lost');
  });

  await test('30 new issue: Tab to + Nadpis then tracker change keeps text', async () => {
    await p.goto(`${BASE}/projects/${PROJECT}/issues/new`);
    const ea = p.locator('.fcl-editor textarea.fcl-editor-add');
    const opts = await p.locator('#issue_tracker_id option').evaluateAll((os) => os.map((o) => o.value));
    if (opts.length < 2) return 'skipped: one tracker';
    await ea.fill('Text pred zmenou');
    await ea.press('Tab');
    const cur = await p.locator('#issue_tracker_id').inputValue();
    await p.locator('#issue_tracker_id').focus();
    await p.selectOption('#issue_tracker_id', opts.find((v) => v !== cur));
    await waitIdle(p);
    await p.waitForTimeout(1000);
    assert(/Text pred zmenou/.test(await p.locator('.fcl-editor .fcl-list').innerText()), 'text lost after tracker change');
  });

  await test('31 page load does not focus the add field', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    await block(p).waitFor();
    await p.waitForTimeout(500);
    const state = await p.evaluate(() => {
      const a = document.querySelector('#friendly-checklist textarea.fcl-add');
      return { focused: document.activeElement === a, disabled: a.disabled, y: window.scrollY };
    });
    assert(!state.focused, 'add field focused on load');
    assert(!state.disabled, 'add field left disabled');
    assert(state.y === 0, 'page scrolled to ' + state.y);
    await addArea(p).click();
    await addArea(p).fill('Po nacteni');
    await addArea(p).press('Enter');
    await waitIdle(p);
    assert(await row(p, 'Po nacteni').count() === 1, 'add after load failed');
  });

  await test('32 paste: markdown task markers, NBSP, lone CR', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    const cases = ['- [ ] a\n* [x] b\n- [X] c\n- [] d\n-  [ ]  e\n[x] f\n- [abc] g', 'a\rb\r\nc\n\rd',
      '\u00A0 Koupit\u00A0chleba \u00A0\n\u00A0\n\u202F#\u00A0Sekce\u2007a\n-\u00A0[\u00A0]\u00A0x',
      '\uFEFF#\u3000Nadpis\u2028\n-\u2000[x]\u205Fa\u1680b\n\f\v\t\n\0x\0y\0'];
    const out = await p.evaluate((xs) => xs.map((x) => window.FriendlyChecklists.parseLines(x).map((i) => (i.section ? '# ' : '') + i.subject).join('|')), cases);
    const exp = ['a|b|c|d|e|f|[abc] g', 'a|b|c|d', 'Koupit chleba|# Sekce a|x', '# Nadpis|a b|x y'];
    assert(JSON.stringify(out) === JSON.stringify(exp), 'parseLines got ' + JSON.stringify(out));
    await add(p, '- [ ] Md jedna\r- [x] Md\u00A0dva');
    assert(await itemRow(p, 'Md jedna').count() === 1, 'block: Md jedna missing');
    const t = (await itemRow(p, 'Md dva').locator('.fcl-subject').innerText()).trim();
    assert(t === 'Md dva', 'block: got ' + JSON.stringify(t));
    assert(await itemRow(p, '[').count() === 0, 'block: marker left in text');
    await p.goto(`${BASE}/projects/${PROJECT}/issues/new`);
    const ea = p.locator('.fcl-editor textarea.fcl-editor-add');
    await ea.fill('- [ ] Nove jedna\r* [x] Nove dva');
    await ea.press('Enter');
    const items = (await p.locator('.fcl-editor .fcl-list .fcl-subject').allInnerTexts()).map((x) => x.trim());
    assert(items.join('|') === 'Nove jedna|Nove dva', 'editor items: ' + items.join('|'));
  });

  await test('33 add field unlocks when a handler throws', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    const area = addArea(p);
    await area.fill('Vyjimka v obsluze');
    await ed.ctx.setOffline(true);
    await p.evaluate(() => {
      const d = Object.getOwnPropertyDescriptor(Element.prototype, 'scrollHeight');
      window.__fclRestore = () => Object.defineProperty(Element.prototype, 'scrollHeight', d);
      Object.defineProperty(Element.prototype, 'scrollHeight', { configurable: true, get() { throw new Error('boom'); } });
    });
    await area.press('Enter');
    await p.waitForTimeout(1500);
    await p.evaluate(() => window.__fclRestore());
    await ed.ctx.setOffline(false);
    const live = addArea(p);
    assert(!(await live.isDisabled()), 'add field stays disabled');
    assert(await live.inputValue() === 'Vyjimka v obsluze', 'text lost: ' + await live.inputValue());
    assert(!(await sectionBtn(p).isDisabled()), 'heading button stays disabled');
    await live.fill('');
  });

  await test('34 checkbox unlocks when a handler throws', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    await add(p, 'Zamek checkboxu');
    const box = row(p, 'Zamek checkboxu').locator('input.fcl-check');
    const was = await box.isChecked();
    await ed.ctx.setOffline(true);
    await p.evaluate(() => {
      const orig = DOMTokenList.prototype.toggle;
      let n = 0;
      window.__fclRestore = () => { DOMTokenList.prototype.toggle = orig; };
      DOMTokenList.prototype.toggle = function (c) {
        if (c === 'fcl-row--done' && ++n === 2) throw new Error('boom');
        return orig.apply(this, arguments);
      };
    });
    await box.click();
    await p.waitForTimeout(1500);
    await p.evaluate(() => window.__fclRestore());
    await ed.ctx.setOffline(false);
    const live = row(p, 'Zamek checkboxu').locator('input.fcl-check');
    assert(!(await live.isDisabled()), 'checkbox stays disabled');
    await p.reload();
    assert(await row(p, 'Zamek checkboxu').locator('input.fcl-check').isChecked() === was, 'offline toggle was saved');
  });

  await test('35 new issue: one submit listener after tracker changes', async () => {
    await p.goto(`${BASE}/projects/${PROJECT}/issues/new`);
    await p.evaluate(() => {
      window.__fclSubmits = 0;
      const orig = EventTarget.prototype.addEventListener;
      EventTarget.prototype.addEventListener = function (type) {
        if (type === 'submit' && this.id === 'issue-form' && /redmine_friendly_checklists/.test(new Error().stack)) window.__fclSubmits++;
        return orig.apply(this, arguments);
      };
    });
    const opts = await p.locator('#issue_tracker_id option').evaluateAll((os) => os.map((o) => o.value));
    if (opts.length < 2) return 'skipped: one tracker';
    const cur = await p.locator('#issue_tracker_id').inputValue();
    for (const v of [opts.find((x) => x !== cur), cur]) {
      await p.selectOption('#issue_tracker_id', v);
      await waitIdle(p);
      await p.waitForTimeout(800);
    }
    assert(await p.locator('.fcl-editor').count() === 1, 'editor missing after tracker change');
    const n = await p.evaluate(() => window.__fclSubmits);
    assert(n === 0, 'extra submit listeners: ' + n);
    const ea = p.locator('.fcl-editor textarea.fcl-editor-add');
    await ea.fill('Po zmene trackeru');
    await p.fill('#issue_subject', 'FCL smoke submit listener');
    await Promise.all([p.waitForNavigation(), p.locator('#issue-form input[name=commit]').first().click()]);
    await block(p).waitFor();
    const texts = (await rows(p).locator('.fcl-subject').allInnerTexts()).map((s) => s.trim());
    assert(texts.join('|') === 'Po zmene trackeru', 'items: ' + texts.join('|'));
  });

  await test('36 assignee popover: Esc closes from the list, focus returns', async () => {
    await p.goto(`${BASE}/issues/${ISSUE}`);
    const r = row(p, 'Zamek checkboxu');
    const id = await r.getAttribute('data-id');
    const btnSel = `#friendly-checklist li.fcl-row[data-id="${id}"] button.fcl-assign`;
    await r.hover();
    await p.locator(btnSel).click();
    await p.locator('.fcl-pop li').first().focus();
    await p.keyboard.press('Escape');
    assert(await p.locator('.fcl-pop').count() === 0, 'popover open after Esc from list');
    assert(await p.evaluate((s) => document.activeElement === document.querySelector(s), btnSel), 'focus not back on button (list Esc)');
    await p.locator(btnSel).click();
    await p.keyboard.press('Escape');
    assert(await p.locator('.fcl-pop').count() === 0, 'popover open after Esc from search');
    assert(await p.evaluate((s) => document.activeElement === document.querySelector(s), btnSel), 'focus not back on button (search Esc)');
    await p.locator(btnSel).click();
    await p.locator('.fcl-pop li').nth(1).focus();
    await p.keyboard.press('Enter');
    await waitIdle(p);
    assert(await p.locator('.fcl-pop').count() === 0, 'popover open after choice');
    assert(await p.evaluate((s) => document.activeElement === document.querySelector(s), btnSel), 'focus not back on button after choice');
    await p.route('**/checklist_items/*', async (route) => {
      if (route.request().method() === 'PATCH') await new Promise((r) => setTimeout(r, 1500));
      await route.continue();
    });
    await p.locator(btnSel).click();
    await p.locator('.fcl-pop li').first().focus();
    const patched = p.waitForResponse((r) => r.request().method() === 'PATCH' && r.url().includes('/checklist_items/'));
    await p.keyboard.press('Enter');
    await addArea(p).focus();
    await patched;
    await p.waitForTimeout(500);
    await p.unroute('**/checklist_items/*');
    assert(await p.evaluate(() => document.activeElement && document.activeElement.matches('#friendly-checklist textarea.fcl-add')), 'slow response stole focus from the add field');
  });

  const vi = await login(browser, 'fcl_viewer');
  await test('14a viewer read-only', async () => {
    await vi.page.goto(`${BASE}/issues/${ISSUE}`);
    await block(vi.page).waitFor();
    assert(await vi.page.locator('#friendly-checklist textarea.fcl-add').count() === 0, 'viewer has add');
    assert(await vi.page.locator('#friendly-checklist button.fcl-delete').count() === 0, 'viewer has delete');
    assert(await vi.page.locator('#friendly-checklist input.fcl-check').first().isDisabled(), 'checkbox enabled');
  });

  const bl = await login(browser, 'fcl_blind');
  await test('14b blind sees nothing', async () => {
    await bl.page.goto(`${BASE}/issues/${ISSUE}`);
    assert(await block(bl.page).count() === 0, 'blind sees block');
    assert(!/Checklist|Objednat HW|Radek/.test(await historyText(bl.page)), 'blind sees history');
    await bl.page.goto(`${BASE}/projects/${PROJECT}/issues?set_filter=1&c[]=subject&c[]=friendly_checklist`);
    assert(await bl.page.locator('td.friendly_checklist').count() === 0, 'blind has column');
    assert(await bl.page.locator('option[value="friendly_checklist"]').count() === 0, 'blind has filter');
  });

  await test('20 atom feeds for blind', async () => {
    const r1 = await bl.page.request.get(`${BASE}/issues/changes.atom?project_id=${PROJECT}`);
    const r2 = await bl.page.request.get(`${BASE}/projects/${PROJECT}/activity.atom`);
    const t = (await r1.text()) + (await r2.text());
    assert(!/Objednat HW|Radek dva|Checklist:/.test(t), 'checklist text in atom');
    return `status ${r1.status()}/${r2.status()}`;
  });

  const ad = await login(browser, 'fcl_admin');
  await test('16 plugin switch off/on', async () => {
    const a = ad.page;
    const save = async () => Promise.all([a.waitForNavigation(), a.locator('form input[type=submit]').last().click()]);
    await a.goto(`${BASE}/settings/plugin/redmine_friendly_checklists`);
    await a.uncheck('#settings_enabled');
    await save();
    await p.goto(`${BASE}/issues/${ISSUE}`);
    const off = await block(p).count();
    const h = await historyText(p);
    await a.goto(`${BASE}/settings/plugin/redmine_friendly_checklists`);
    await a.check('#settings_enabled');
    await save();
    await p.goto(`${BASE}/issues/${ISSUE}`);
    assert(off === 0, 'block visible while disabled');
    assert(!/Objednat HW/.test(h), 'history visible while disabled');
    assert(await block(p).count() === 1, 'block not back');
  });

  fs.writeFileSync(path.join(__dirname, 'results.json'), JSON.stringify(results, null, 2));
  await browser.close();
  const failed = results.filter((r) => !r.ok).length;
  console.log(`\n${results.length - failed}/${results.length} passed`);
  process.exit(failed ? 1 : 0);
})();
