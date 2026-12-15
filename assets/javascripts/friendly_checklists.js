(function () {
  'use strict';

  var HIDE_KEY = 'fcl-hide-done';
  var ICON_OPEN = '<svg class="fcl-icon" width="16" height="16" viewBox="0 0 24 24" aria-hidden="true" ';
  var ICON_DELETE = ICON_OPEN + 'fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M6 6l12 12M18 6 6 18"/></svg>';
  var ICON_HANDLE = ICON_OPEN + 'fill="currentColor" stroke="none"><circle cx="9" cy="6" r="1.5"/><circle cx="15" cy="6" r="1.5"/><circle cx="9" cy="12" r="1.5"/><circle cx="15" cy="12" r="1.5"/><circle cx="9" cy="18" r="1.5"/><circle cx="15" cy="18" r="1.5"/></svg>';

  function cfg() {
    return (window.FriendlyChecklistsConfig && window.FriendlyChecklistsConfig.i18n) || {};
  }

  function csrf() {
    var m = document.querySelector('meta[name="csrf-token"]');
    return m ? m.getAttribute('content') : '';
  }

  function storeGet(key) {
    try { return window.localStorage.getItem(key); } catch (e) { return null; }
  }

  function storeSet(key, value) {
    try { window.localStorage.setItem(key, value); } catch (e) {}
  }

  function blockOf(el) {
    return el.closest('[data-fcl-block]');
  }

  function flash(block, text) {
    var box = block && block.querySelector('.fcl-flash');
    if (!box) return;
    box.textContent = text || '';
    box.classList.toggle('fcl-flash--on', !!text);
  }

  function liveBlock(block) {
    if (block.isConnected) return block;
    return document.getElementById('friendly-checklist') || document.querySelector('[data-fcl-block]') || block;
  }

  function replaceBlock(block, html) {
    block = liveBlock(block);
    var tmp = document.createElement('div');
    tmp.innerHTML = html.trim();
    var fresh = tmp.firstElementChild;
    if (!fresh) return block;
    var old = block.querySelector('.fcl-add');
    var draft = old && !old.disabled ? { value: old.value, section: inSectionMode(old), focus: document.activeElement === old } : null;
    var keep = block.querySelector('.fcl-assign:focus');
    keep = keep && rowOf(keep).dataset.id;
    block.parentNode.replaceChild(fresh, block);
    setupBlock(fresh);
    if (keep) focusAssign(fresh.querySelector('[data-id="' + keep + '"]'));
    var area = fresh.querySelector('.fcl-add');
    if (draft && area) {
      area.value = draft.value;
      autoGrow(area);
      if (draft.section) setSectionMode(area, true);
      if (draft.focus) area.focus();
    }
    return fresh;
  }

  function syncIssue(data) {
    ['lock_version', 'done_ratio'].forEach(function (k) {
      if (data[k] != null) document.querySelectorAll('[name="issue[' + k + ']"]').forEach(function (f) { f.value = data[k]; });
    });
    var bar = document.querySelector('.attributes .progress .value');
    if (bar && data.progress) bar.innerHTML = data.progress;
  }

  function send(block, method, url, body) {
    return fetch(url, {
      method: method,
      headers: { Accept: 'application/json', 'Content-Type': 'application/json', 'X-CSRF-Token': csrf(), 'X-Requested-With': 'XMLHttpRequest' },
      body: body ? JSON.stringify(body) : null
    }).then(function (res) {
      return res.json().catch(function () { return { ok: false, errors: [] }; });
    }).then(function (data) {
      var target = liveBlock(block);
      if (data && data.ok) syncIssue(data);
      if (data && data.html) {
        try { target = replaceBlock(block, data.html); } catch (e) { target = liveBlock(block); }
      }
      if (!data || !data.ok) flash(target, (data && data.errors && data.errors.join(' ')) || cfg().error);
      if (data) data.fclBlock = target;
      return data;
    }, function () {
      var target = liveBlock(block);
      flash(target, cfg().error);
      return { ok: false, fclBlock: target };
    });
  }

  function rowOf(el) {
    return el.closest('.fcl-row');
  }

  function composing(e) {
    return e.isComposing || e.keyCode === 229;
  }

  function splitLines(text) {
    return String(text || '').split(/\r\n|\r|\n/);
  }

  function sectionSubject(text) {
    return splitLines(text).map(function (l) { return l.trim(); }).filter(function (l) { return l.length; }).join(' ').replace(/^#+(?:\s+|$)/, '').trim();
  }

  function sectionButtonOf(area) {
    var wrap = area.closest('.fcl-add-row');
    return wrap ? wrap.querySelector('.fcl-add-section') : null;
  }

  function inSectionMode(area) {
    return area.classList.contains('fcl-add--section');
  }

  function setSectionMode(area, on) {
    var btn = sectionButtonOf(area);
    if (area.dataset.placeholder === undefined) area.dataset.placeholder = area.placeholder;
    area.classList.toggle('fcl-add--section', on);
    area.placeholder = on && btn ? (btn.dataset.placeholder || '') : area.dataset.placeholder;
    area.setAttribute('aria-label', area.placeholder);
    if (btn) btn.setAttribute('aria-pressed', on ? 'true' : 'false');
  }

  function toggleSectionMode(area) {
    setSectionMode(area, !inSectionMode(area));
    area.focus();
  }

  function onToggle(input) {
    var row = rowOf(input);
    var block = blockOf(input);
    var wanted = input.checked;
    input.disabled = true;
    row.classList.toggle('fcl-row--done', wanted);
    send(block, 'POST', row.dataset.toggleUrl, { done: wanted ? '1' : '0' }).then(function (data) {
      if (data && data.html) return;
      if (!data || !data.ok) {
        input.checked = !wanted;
        row.classList.toggle('fcl-row--done', !wanted);
      }
    }).catch(function () {}).then(function () {
      if (input.isConnected) input.disabled = false;
    });
  }

  function startEdit(span) {
    var row = rowOf(span);
    var block = blockOf(span);
    if (row.querySelector('.fcl-edit')) return;
    var input = document.createElement('input');
    input.type = 'text';
    input.className = 'fcl-edit';
    input.value = span.textContent;
    input.maxLength = 512;
    span.style.display = 'none';
    span.parentNode.insertBefore(input, span.nextSibling);
    input.focus();
    input.select();
    var done = false;
    function finish(save) {
      if (done) return;
      done = true;
      var value = input.value.trim();
      if (save && value && value !== span.textContent) {
        send(block, 'PATCH', row.dataset.updateUrl, { item: { subject: value } }).then(function (data) {
          if (data && data.html) return;
          if (input.isConnected) input.remove();
          span.style.display = '';
          done = false;
        });
      } else {
        input.remove();
        span.style.display = '';
      }
    }
    input.addEventListener('keydown', function (e) {
      if (e.key === 'Enter') { e.preventDefault(); finish(true); }
      if (e.key === 'Escape') { e.preventDefault(); finish(false); }
    });
    input.addEventListener('blur', function () { finish(true); });
  }

  function onAdd(area, asSection) {
    if (area.disabled) return;
    var block = blockOf(area);
    var text = area.value;
    var section = asSection === true || inSectionMode(area);
    var subject = section ? sectionSubject(text) : text;
    if (!subject.trim()) return;
    var btn = sectionButtonOf(area);
    area.disabled = true;
    if (btn) btn.disabled = true;
    var next = area;
    send(block, 'POST', block.dataset.createUrl, { text: section ? '# ' + subject : text }).then(function (data) {
      var target = (data && data.fclBlock) || block;
      next = (data && data.html) || !area.isConnected ? target.querySelector('.fcl-add') : area;
      if (!next) return;
      if (!data || !data.ok) {
        next.value = text;
        if (section) setSectionMode(next, true);
        autoGrow(next);
      }
    }).catch(function () {}).then(function () {
      if (!next) return;
      next.disabled = false;
      var nextBtn = sectionButtonOf(next);
      if (nextBtn) nextBtn.disabled = false;
      next.focus();
    });
  }

  function autoGrow(area) {
    area.style.height = 'auto';
    area.style.height = area.scrollHeight + 'px';
  }

  function closeDue() {
    var old = document.querySelector('.fcl-due-edit');
    if (old) old.remove();
  }

  function closePopover(focusBack) {
    var old = document.querySelector('.fcl-pop');
    if (!old) return;
    var row = rowOf(old);
    old.remove();
    if (focusBack) focusAssign(row);
  }

  function focusAssign(row) {
    var btn = row && row.querySelector('.fcl-assign');
    if (!btn) return;
    btn.parentNode.style.visibility = 'visible';
    btn.focus();
    btn.parentNode.style.visibility = '';
  }

  function openAssign(button) {
    closePopover();
    var block = blockOf(button);
    var row = rowOf(button);
    var data = block.querySelector('.fcl-assignables');
    var people = [];
    try { people = JSON.parse(data ? data.textContent : '[]'); } catch (e) { people = []; }
    var me = parseInt(block.dataset.me, 10);
    people.sort(function (a, b) { return (b.id === me) - (a.id === me); });
    var pop = document.createElement('div');
    pop.className = 'fcl-pop';
    var search = document.createElement('input');
    search.type = 'search';
    search.placeholder = cfg().search || '';
    pop.appendChild(search);
    var list = document.createElement('ul');
    pop.appendChild(list);
    function choose(id) {
      closePopover(true);
      send(block, 'PATCH', row.dataset.updateUrl, { item: { assigned_to_id: id === null ? '' : String(id) } });
    }
    function render() {
      var q = search.value.toLowerCase();
      list.innerHTML = '';
      var entries = [{ id: null, name: cfg().nobody || '-' }].concat(people);
      entries.forEach(function (p) {
        if (q && p.id !== null && p.name.toLowerCase().indexOf(q) === -1) return;
        var li = document.createElement('li');
        li.textContent = p.id === me ? p.name + ' (' + (cfg().me || '') + ')' : p.name;
        li.tabIndex = 0;
        li.addEventListener('click', function () { choose(p.id); });
        li.addEventListener('keydown', function (e) { if (e.key === 'Enter') { e.preventDefault(); choose(p.id); } });
        list.appendChild(li);
      });
    }
    search.addEventListener('input', render);
    pop.addEventListener('keydown', function (e) { if (e.key === 'Escape') { e.preventDefault(); closePopover(true); } });
    render();
    row.appendChild(pop);
    search.focus();
  }

  function openDue(button) {
    var block = blockOf(button);
    var row = rowOf(button);
    closeDue();
    var current = button.dataset.current || '';
    var edit = document.createElement('span');
    edit.className = 'fcl-due-edit';
    var input = document.createElement('input');
    input.type = 'date';
    input.className = 'fcl-date-input date';
    input.value = current;
    input.setAttribute('aria-label', button.getAttribute('aria-label') || '');
    edit.appendChild(input);
    var clearLabel = cfg().clear_date;
    if (current && clearLabel) {
      var clear = document.createElement('button');
      clear.type = 'button';
      clear.className = 'fcl-due-clear';
      clear.textContent = clearLabel;
      clear.addEventListener('click', function () {
        edit.remove();
        send(block, 'PATCH', row.dataset.updateUrl, { item: { due_date: '' } });
      });
      edit.appendChild(clear);
    }
    row.insertBefore(edit, row.querySelector('.fcl-actions'));
    function commit() {
      var value = input.value;
      if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return;
      var year = parseInt(value.slice(0, 4), 10);
      if (year < 1900 || year > 2100) return;
      edit.remove();
      send(block, 'PATCH', row.dataset.updateUrl, { item: { due_date: value } });
    }
    input.addEventListener('change', commit);
    input.addEventListener('keydown', function (e) {
      if (e.key === 'Enter') { e.preventDefault(); commit(); }
    });
    edit.addEventListener('keydown', function (e) {
      if (e.key === 'Escape') { e.preventDefault(); edit.remove(); }
    });
    input.focus();
    window.requestAnimationFrame(function () {
      if (!input.isConnected || !input.showPicker) return;
      try { input.showPicker(); } catch (e) { input.focus(); }
    });
  }

  function applyHideDone(block) {
    var hide = storeGet(HIDE_KEY) === '1';
    block.classList.toggle('fcl--hide-done', hide);
    var btn = block.querySelector('.fcl-hide-done');
    if (!btn) return;
    btn.setAttribute('aria-pressed', hide ? 'true' : 'false');
    var label = hide ? cfg().show_done : cfg().hide_done;
    if (label) btn.textContent = label;
  }

  function setupSortable(list, onStop) {
    if (!window.jQuery || !window.jQuery.fn.sortable) return;
    window.jQuery(list).sortable({ handle: '.fcl-handle', items: '> li', axis: 'y', tolerance: 'pointer', update: onStop });
  }

  function setupBlock(block) {
    applyHideDone(block);
    if (block.dataset.canEdit === '1') {
      var list = block.querySelector('.fcl-list');
      setupSortable(list, function () {
        var ids = Array.prototype.map.call(list.querySelectorAll('.fcl-row'), function (r) { return r.dataset.id; });
        send(block, 'POST', block.dataset.reorderUrl, { ids: ids });
      });
    }
  }

  document.addEventListener('change', function (e) {
    if (e.target.matches('[data-fcl-block] .fcl-check')) onToggle(e.target);
  });

  document.addEventListener('click', function (e) {
    var t = e.target;
    if (!t.closest('.fcl-pop') && !t.closest('.fcl-assign')) closePopover();
    if (!t.closest('.fcl-due-edit') && !t.closest('.fcl-due')) closeDue();
    if (!t.closest('[data-fcl-block]')) return;
    if (t.matches('.fcl-subject--editable')) startEdit(t);
    else if (t.closest('.fcl-assign')) {
      var btn = t.closest('.fcl-assign');
      if (rowOf(btn).querySelector('.fcl-pop')) closePopover();
      else openAssign(btn);
    }
    else if (t.closest('.fcl-due')) openDue(t.closest('.fcl-due'));
    else if (t.closest('.fcl-delete')) {
      send(blockOf(t), 'DELETE', rowOf(t).dataset.updateUrl, null);
    } else if (t.closest('.fcl-add-section')) {
      var addArea = t.closest('.fcl-add-row').querySelector('.fcl-add');
      if (sectionSubject(addArea.value)) onAdd(addArea, true);
      else toggleSectionMode(addArea);
    } else if (t.matches('.fcl-hide-done')) {
      storeSet(HIDE_KEY, storeGet(HIDE_KEY) === '1' ? '0' : '1');
      applyHideDone(blockOf(t));
    }
  });

  document.addEventListener('keydown', function (e) {
    var t = e.target;
    if (t.matches('.fcl-add') && e.key === 'Escape' && inSectionMode(t)) {
      e.preventDefault();
      setSectionMode(t, false);
      return;
    }
    if (t.matches('[data-fcl-block] .fcl-add') && e.key === 'Enter' && !e.shiftKey && !composing(e)) {
      e.preventDefault();
      onAdd(t);
    }
  });

  document.addEventListener('mousedown', function (e) {
    if (e.target.closest && e.target.closest('.fcl-add-section')) e.preventDefault();
  });

  document.addEventListener('input', function (e) {
    if (e.target.matches('.fcl-add')) autoGrow(e.target);
  });

  window.FriendlyChecklists = window.FriendlyChecklists || {};
  window.FriendlyChecklists.setupSortable = setupSortable;
  window.FriendlyChecklists.sectionSubject = sectionSubject;
  function parseLines(text) {
    return splitLines(text).map(function (l) { return l.replace(/[\0\t\v\f\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF]/g, ' ').trim(); }).filter(function (l) { return l.length && !/^#+$/.test(l); }).map(function (l) {
      if (/^#+[ \t]+\S/.test(l)) return { subject: l.replace(/^#+[ \t]+/, '').trim(), section: true };
      return { subject: l.replace(/^(?:[-*][ \t]+\[[ xX]?\][ \t]*|[-*][ \t]+|\[[ xX]?\][ \t]*)/, '').trim(), section: false };
    }).filter(function (i) { return i.subject.length; });
  }

  function initEditor(root) {
    if (!root || root.dataset.fclReady === '1') return;
    root.dataset.fclReady = '1';
    var source = root.querySelector('.fcl-editor-source');
    var list = root.querySelector('.fcl-list');
    var add = root.querySelector('.fcl-editor-add');
    var sectionBtn = sectionButtonOf(add);
    var items = parseLines(source.value);
    function sync() {
      source.value = items.map(function (i) {
        if (i.section) return '# ' + i.subject;
        if (i.subject.charAt(0) === '[') return '[ ] ' + i.subject;
        return /^(?:#|[-*]\s)/.test(i.subject) ? '- ' + i.subject : i.subject;
      }).join('\n');
    }
    function draw() {
      list.innerHTML = '';
      items.forEach(function (item, index) {
        var li = document.createElement('li');
        li.className = 'fcl-row' + (item.section ? ' fcl-row--section' : '');
        li.dataset.index = String(index);
        var handle = document.createElement('span');
        handle.className = 'fcl-handle';
        handle.innerHTML = ICON_HANDLE;
        var text = document.createElement('span');
        text.className = 'fcl-subject';
        text.textContent = item.subject;
        var actions = document.createElement('span');
        actions.className = 'fcl-actions';
        var del = document.createElement('button');
        del.type = 'button';
        del.innerHTML = ICON_DELETE;
        del.setAttribute('aria-label', root.dataset.deleteLabel || '');
        del.addEventListener('click', function () { items.splice(index, 1); sync(); draw(); });
        actions.appendChild(del);
        li.appendChild(handle);
        li.appendChild(text);
        li.appendChild(actions);
        list.appendChild(li);
      });
    }
    function flush(asSection) {
      if (!add.value.trim()) return;
      var section = asSection === true || inSectionMode(add);
      var subject = section ? sectionSubject(add.value) : '';
      var added = section ? (subject ? [{ subject: subject, section: true }] : []) : parseLines(add.value);
      if (!added.length) return;
      items = items.concat(added);
      add.value = '';
      add.style.height = 'auto';
      if (section) setSectionMode(add, false);
      sync();
      draw();
    }
    add.addEventListener('keydown', function (e) {
      if (e.key !== 'Enter' || e.shiftKey || composing(e)) return;
      e.preventDefault();
      flush();
    });
    add.addEventListener('blur', function (e) {
      if (sectionBtn && e.relatedTarget === sectionBtn) return;
      flush();
    });
    if (sectionBtn) {
      sectionBtn.addEventListener('click', function () {
        if (sectionSubject(add.value)) flush(true);
        else toggleSectionMode(add);
      });
      sectionBtn.addEventListener('blur', function (e) {
        if (e.relatedTarget !== add) flush();
      });
    }
    root.fclFlush = flush;
    var form = root.closest('form');
    if (form && form.dataset.fclSubmit !== '1') {
      form.dataset.fclSubmit = '1';
      form.addEventListener('submit', function () {
        var current = form.querySelector('[data-fcl-editor]');
        if (current && current.fclFlush) current.fclFlush();
      });
    }
    setupSortable(list, function () {
      var order = Array.prototype.map.call(list.querySelectorAll('.fcl-row'), function (r) { return parseInt(r.dataset.index, 10); });
      items = order.map(function (i) { return items[i]; });
      sync();
      draw();
    });
    draw();
  }

  window.FriendlyChecklists.initEditor = initEditor;
  window.FriendlyChecklists.parseLines = parseLines;

  function holdDefaultFocus() {
    if (!window.jQuery) return;
    var held = Array.prototype.filter.call(document.querySelectorAll('[data-fcl-block] .fcl-add'), function (a) { return !a.disabled; });
    if (!held.length) return;
    held.forEach(function (a) { a.disabled = true; });
    window.jQuery(function () {
      window.setTimeout(function () { held.forEach(function (a) { a.disabled = false; }); }, 0);
    });
  }

  function boot() {
    document.querySelectorAll('[data-fcl-block]').forEach(setupBlock);
    holdDefaultFocus();
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot);
  else boot();
})();
