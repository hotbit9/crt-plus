// The bookmarks manager's script (bookmarks-page.html). NativeWebView runs it
// in the manager's own script world as the manager comes up, and again when
// the bookmarks change elsewhere. That world alone has the crtBookmarks
// handler, and the manager's document runs no script of its own, so this is
// the one script that reads or changes the bookmarks. The page is made of
// elements and text alone, a title or address never read as markup, and
// every id stays in here, out of the document.
//
// Only the person works the page: an event no person made (not trusted)
// does nothing, nor one in the first half second the bookmarks show, so
// that a click meant for what was there before cannot land on them.
(function () {
  'use strict';
  if (location.href !== 'crtplus://bookmarks/') return;
  // Run again in the same page: the bookmarks have changed.
  if (typeof window.refreshBookmarks === 'function') {
    window.refreshBookmarks();
    return;
  }

  // How long the bookmarks show before the page answers the person, and how
  // long a message stays on the status line.
  var ARM_MS = 500;
  var STATUS_MS = 8000;
  // From the answers (SplitPane's _bookmarksRequest): the root folder's
  // name, as the Bookmarks menu's Add Bookmark has it, and the longest title
  // or folder name BrowsingStore keeps, and address; 0 for none known.
  var rootName = '';
  var nameMax = 0;
  var urlMax = 0;
  var SVG = 'http://www.w3.org/2000/svg';
  // [side of the view box, path].
  var ICONS = {
    chevron: [12, 'M4.5 2.5 8 6 4.5 9.5'],
    folder: [16, 'M1.5 4A1.5 1.5 0 0 1 3 2.5h3.2l1.5 1.5H13a1.5 1.5 0 0 1 1.5 1.5V12a1.5 1.5 0 0 1-1.5 1.5H3A1.5 1.5 0 0 1 1.5 12z'],
    globe: [16, 'M8 2a6 6 0 1 0 0 12A6 6 0 1 0 8 2zM2 8h12M8 2c-2.2 2.2-2.2 9.8 0 12M8 2c2.2 2.2 2.2 9.8 0 12']
  };

  var treeBox = null, statusBox = null;
  var started = false;
  // The bookmarks as the last answer brought them, and where each node is:
  // id -> {node, parent, index}.
  var root = null;
  var places = new Map();
  // The folders shown open.
  var expanded = new Set();
  // The editor open, with what is typed in it: {kind: 'bookmark', id,
  // title, url}, {kind: 'rename', id, name} or {kind: 'newFolder', id (the
  // folder it goes in), name}.
  var editing = null;
  // The folder whose deletion waits for a yes, and the node being dragged.
  var confirming = '';
  var dragging = '';
  var marked = null;
  // The page is going (pagehide): nothing more is asked or shown.
  var gone = false;
  var armedAt = Infinity;
  var asked = 0, answered = 0;
  var statusTimer = 0;
  // The page's controls, each found again by its key after the page is made
  // again, to give the focus back; and the key to focus after the next one.
  var keyOf = new WeakMap();
  var byKey = new Map();
  var focusNext = '';

  // Every listener of the page's but the page's own comings and goings:
  // `fn` runs only for what the person does (see above); else `refused`,
  // when given.
  function listen(target, type, fn, refused) {
    target.addEventListener(type, function (e) {
      if (e.isTrusted && !gone && performance.now() >= armedAt) fn(e);
      else if (refused) refused(e);
    });
  }

  // Ask for `request` (NativeWebView::bookmarksHandler's). Its answer brings
  // the bookmarks as they are then, which the page shows; `done` runs first
  // when the request was done.
  function ask(request, done) {
    var handlers = window.webkit && window.webkit.messageHandlers;
    if (gone || !handlers || !handlers.crtBookmarks) return;
    var serial = ++asked;
    handlers.crtBookmarks.postMessage(request).then(function (answer) {
      if (gone || !answer || typeof answer !== 'object') return;
      // The pointer moved: nothing to show again, which would undo atHand.
      if (request.op === 'pointer') return;
      if (typeof answer.dark === 'boolean')
        document.documentElement.dataset.theme = answer.dark ? 'dark' : 'light';
      if (typeof answer.rootName === 'string') rootName = answer.rootName;
      if (Number.isInteger(answer.nameMax) && answer.nameMax > 0) nameMax = answer.nameMax;
      if (Number.isInteger(answer.urlMax) && answer.urlMax > 0) urlMax = answer.urlMax;
      var error = typeof answer.error === 'string' ? answer.error : '';
      if (error) say(error, true);
      else if (request.op !== 'load') say('');
      if (!error && done) done();
      var tree = clean(answer.tree);
      if (tree && tree.type === 'folder' && serial > answered) {
        answered = serial;
        root = tree;
      }
      render();
    }, function () {
      if (!gone) say('The bookmarks could not be reached.', true);
    });
  }

  function say(text, error) {
    statusBox.textContent = text;
    statusBox.classList.toggle('error', !!error);
    clearTimeout(statusTimer);
    if (text) statusTimer = setTimeout(function () { say(''); }, STATUS_MS);
  }

  // A node of the answer's tree as the page shows it; null for anything of
  // another shape, which is left out.
  function clean(node) {
    if (!node || typeof node !== 'object' || typeof node.id !== 'string' || node.id === '') return null;
    if (node.type === 'bookmark' && typeof node.url === 'string')
      return { id: node.id, type: 'bookmark', title: typeof node.title === 'string' ? node.title : '', url: node.url };
    if (node.type !== 'folder' || !Array.isArray(node.children)) return null;
    return { id: node.id, type: 'folder', name: typeof node.name === 'string' ? node.name : '',
             children: node.children.map(clean).filter(Boolean) };
  }

  function locate(node, parent, index) {
    places.set(node.id, { node: node, parent: parent, index: index });
    if (node.type === 'folder')
      node.children.forEach(function (child, i) { locate(child, node, i); });
  }

  // Make the page again from `root`, with the open folders, the editor and
  // the focus as they were.
  function render() {
    if (!root || gone) return;
    var active = document.activeElement;
    var key = focusNext || keyOf.get(active) || '';
    var selection = !focusNext && active && active.localName === 'input'
                  ? [active.selectionStart, active.selectionEnd, active.selectionDirection] : null;
    var restoring = !focusNext;
    focusNext = '';
    places = new Map();
    locate(root, null, -1);
    if (editing && !places.has(editing.id)) editing = null;
    if (confirming && !places.has(confirming)) confirming = '';
    if (dragging && !places.has(dragging)) dragging = '';
    expanded.forEach(function (id) {
      var at = places.get(id);
      if (!at || at.node.type !== 'folder') expanded.delete(id);
    });
    byKey = new Map();
    marked = null;
    var list = make('ul');
    list.appendChild(folderItem(root));
    treeBox.replaceChildren(list);
    var target = key ? byKey.get(key) : null;
    if (target) {
      target.focus({ preventScroll: restoring });
      if (selection) target.setSelectionRange(selection[0], selection[1], selection[2]);
      else if (!restoring && target.localName === 'input') target.select();
    }
    if (armedAt === Infinity) armedAt = performance.now() + ARM_MS;
    showAtHand();
    movePointerAlong();
  }

  // --- The tree ---------------------------------------------------------------

  function folderItem(folder) {
    var top = folder === root;
    var open = top || expanded.has(folder.id);
    var li = make('li');
    var row = make('div', 'row');
    li.appendChild(row);
    if (top) {
      row.classList.add('root');
      var label = make('span', 'label-only');
      label.appendChild(icon('folder'));
      label.appendChild(make('span', 'name', rootName));
      row.appendChild(label);
    } else if (isEditing('rename', folder.id)) {
      row.appendChild(make('span', 'spacer'));
      row.appendChild(icon('folder'));
      row.appendChild(nameEditor('rename-name:' + folder.id, function (name, done) {
        ask({ op: 'renameFolder', id: folder.id, name: name }, done);
      }));
    } else {
      var toggle = button('toggle', 'toggle:' + folder.id, function () { toggleFolder(folder.id); });
      toggle.setAttribute('aria-expanded', String(open));
      toggle.appendChild(icon('chevron'));
      toggle.appendChild(icon('folder'));
      toggle.appendChild(make('span', 'name', folder.name));
      row.appendChild(toggle);
    }
    if (!isEditing('rename', folder.id)) {
      row.appendChild(confirming === folder.id ? confirmDelete(folder) : folderActions(folder));
      if (!top) draggable(row, folder);
    }
    dropTarget(row, folder);
    if (open) {
      var list = make('ul', top ? 'top' : '');
      folder.children.forEach(function (child) {
        list.appendChild(child.type === 'folder' ? folderItem(child) : bookmarkItem(child));
      });
      if (isEditing('newFolder', folder.id)) list.appendChild(newFolderItem(folder));
      else if (folder.children.length === 0) list.appendChild(make('li', 'empty', top ? 'No bookmarks' : 'Empty'));
      li.appendChild(list);
    }
    return li;
  }

  function bookmarkItem(bookmark) {
    var li = make('li', 'bookmark');
    var row = make('div', 'row');
    li.appendChild(row);
    if (isEditing('bookmark', bookmark.id)) {
      row.appendChild(icon('globe'));
      row.appendChild(bookmarkEditor(bookmark));
    } else {
      var open = button('open', 'open:' + bookmark.id, function () { ask({ op: 'open', id: bookmark.id }); });
      open.title = bookmark.url;
      open.appendChild(icon('globe'));
      open.appendChild(make('span', 'name', nameOf(bookmark)));
      row.appendChild(open);
      row.appendChild(make('span', 'url', shortUrl(bookmark.url)));
      var actions = make('span', 'actions');
      actions.appendChild(action('Edit', 'Edit', 'edit', bookmark, function () {
        edit({ kind: 'bookmark', id: bookmark.id, title: bookmark.title, url: bookmark.url }, 'edit-title:' + bookmark.id);
      }));
      moveControls(actions, bookmark);
      actions.appendChild(deleteAction(bookmark));
      row.appendChild(actions);
      draggable(row, bookmark);
    }
    dropTarget(row, bookmark);
    return li;
  }

  function folderActions(folder) {
    var actions = make('span', 'actions');
    if (folder !== root)
      actions.appendChild(action('Rename', 'Rename', 'rename', folder, function () {
        edit({ kind: 'rename', id: folder.id, name: folder.name }, 'rename-name:' + folder.id);
      }));
    actions.appendChild(action('New Folder', 'New Folder', 'new', folder, function () {
      expanded.add(folder.id);
      saveExpanded();
      edit({ kind: 'newFolder', id: folder.id, name: '' }, 'new-name:' + folder.id);
    }));
    if (folder !== root) {
      moveControls(actions, folder);
      actions.appendChild(deleteAction(folder));
    }
    return actions;
  }

  // Move to…, then up and down among the node's neighbours.
  function moveControls(actions, node) {
    var at = places.get(node.id);
    actions.appendChild(moveMenu(node, at));
    var up = action('↑', 'Move Up', 'up', node, function (e) {
      move(node, at.parent, at.index - 1, pointerOn(e, 'up:' + node.id));
    }, 'arrow');
    up.disabled = at.index === 0;
    var down = action('↓', 'Move Down', 'down', node, function (e) {
      move(node, at.parent, at.index + 1, pointerOn(e, 'down:' + node.id));
    }, 'arrow');
    down.disabled = at.index === at.parent.children.length - 1;
    actions.appendChild(up);
    actions.appendChild(down);
  }

  // Every folder but the one holding `node` and, for a folder, itself and
  // those in it, each set in by its depth. Filled in as it is about to
  // open, as a page of many rows would hold many folders many times over.
  function moveMenu(node, at) {
    var menu = make('select', 'move');
    menu.setAttribute('aria-label', 'Move to: ' + nameOf(node));
    register(menu, 'move:' + node.id);
    var first = make('option', '', 'Move to…');
    first.value = '';
    first.disabled = true;
    menu.appendChild(first);
    menu.selectedIndex = 0;
    var targets = null;
    function fill() {
      if (targets) return;
      targets = [];
      (function walk(folder, depth) {
        if (folder === node) return;
        if (folder !== at.parent) {
          var option = make('option', '', '   '.repeat(depth) + nameOf(folder));
          option.value = String(targets.length);
          targets.push(folder);
          menu.appendChild(option);
        }
        folder.children.forEach(function (child) { if (child.type === 'folder') walk(child, depth + 1); });
      })(root, 0);
    }
    menu.addEventListener('mousedown', fill);
    menu.addEventListener('focus', fill);
    listen(menu, 'change', function () {
      var folder = targets ? targets[Number(menu.value)] : null;
      menu.selectedIndex = 0;
      if (folder) move(node, folder);
    }, function () { menu.selectedIndex = 0; });
    return menu;
  }

  function deleteAction(node) {
    return action('Delete', 'Delete', 'delete', node, function () {
      if (node.type === 'folder' && node.children.length > 0) {
        confirming = node.id;
        editing = null;
        focusNext = 'confirm-no:' + node.id;
        render();
      } else {
        ask({ op: 'delete', id: node.id });
      }
    }, 'danger');
  }

  // Asked in the row before a folder goes with what it holds. Cancel takes
  // the place Delete had, so that a second click on Delete cancels.
  function confirmDelete(folder) {
    var box = make('span', 'confirm');
    box.appendChild(make('span', 'question', 'Delete “' + folder.name + '” and ' + contents(folder) + '?'));
    box.appendChild(action('Delete', 'Delete', 'confirm-yes', folder, function () {
      confirming = '';
      ask({ op: 'delete', id: folder.id });
    }, 'danger'));
    box.appendChild(action('Cancel', 'Cancel', 'confirm-no', folder, function () {
      confirming = '';
      focusNext = 'delete:' + folder.id;
      render();
    }));
    return box;
  }

  function contents(folder) {
    var bookmarks = 0, folders = 0;
    (function count(f) {
      f.children.forEach(function (n) {
        if (n.type === 'folder') {
          folders++;
          count(n);
        } else {
          bookmarks++;
        }
      });
    })(folder);
    var parts = [];
    if (bookmarks) parts.push(bookmarks + (bookmarks === 1 ? ' bookmark' : ' bookmarks'));
    if (folders) parts.push(folders + (folders === 1 ? ' folder' : ' folders'));
    return 'the ' + parts.join(' and ') + ' in it';
  }

  // An arrow clicked with the pointer (not from the keyboard, detail 0):
  // once the row has moved, the pointer goes along with it, so that the
  // arrow is under it again for the next click. pointerOn gives the arrow's
  // key and its centre before; the move's answer hands it to the render
  // showing the row in its new place (movePointerAlong).
  var pointerFollows = null;
  function pointerOn(e, key) {
    if (!e || e.detail === 0) return null;
    var box = e.currentTarget.getBoundingClientRect();
    return { key: key, x: box.left + box.width / 2, y: box.top + box.height / 2 };
  }
  function movePointerAlong() {
    var follow = pointerFollows;
    if (!follow) return;
    pointerFollows = null;
    var arrow = byKey.get(follow.key);
    if (!arrow) return;
    arrow.scrollIntoView({ block: 'nearest' });
    var box = arrow.getBoundingClientRect();
    var x = box.left + box.width / 2, y = box.top + box.height / 2;
    var dx = Math.round(x - follow.x), dy = Math.round(y - follow.y);
    // 4000: the farthest NativeWebView moves the pointer (nativewebview.mm
    // MaxPointerShift), which refuses a longer move.
    if (!(dx || dy) || Math.abs(dx) > 4000 || Math.abs(dy) > 4000) return;
    atHand = { key: follow.key, x: x, y: y };
    document.documentElement.classList.add('pointer-moved');
    showAtHand();
    ask({ op: 'pointer', dx: dx, dy: dy });
  }

  // The row the pointer was moved along with, by its arrow's key, and where
  // the pointer went: shown as hovered until the mouse moves from there,
  // through every render meanwhile.
  var atHand = null;
  function showAtHand() {
    var arrow = atHand && byKey.get(atHand.key);
    var row = arrow && arrow.closest('.row');
    if (row) row.classList.add('at-hand');
  }
  function dropAtHand() {
    if (!atHand) return;
    var row = treeBox.querySelector('.row.at-hand');
    if (row) row.classList.remove('at-hand');
    document.documentElement.classList.remove('pointer-moved');
    atHand = null;
  }
  document.addEventListener('pointermove', function (e) {
    if (e.isTrusted && atHand && Math.hypot(e.clientX - atHand.x, e.clientY - atHand.y) > 3) dropAtHand();
  });

  function move(node, folder, index, follow) {
    var request = { op: 'move', id: node.id, folderId: folder.id };
    if (index !== undefined) request.index = index;
    ask(request, follow ? function () { pointerFollows = follow; } : undefined);
  }

  function toggleFolder(id) {
    if (expanded.has(id)) {
      expanded.delete(id);
      if (isEditing('newFolder', id)) editing = null;
    } else {
      expanded.add(id);
    }
    saveExpanded();
    render();
  }

  // The folders open, kept with the page's place in the history, so that
  // going back to the page shows them open again. Losing them loses
  // nothing else, so a browser refusing to keep them is let be.
  function saveExpanded() {
    try {
      history.replaceState({ expanded: Array.from(expanded) }, '');
    } catch (e) {
    }
  }

  function loadExpanded() {
    var state = history.state;
    if (state && Array.isArray(state.expanded))
      state.expanded.forEach(function (id) { if (typeof id === 'string' && id !== '') expanded.add(id); });
  }

  // --- Editors ----------------------------------------------------------------

  function isEditing(kind, id) {
    return !!editing && editing.kind === kind && editing.id === id;
  }

  function edit(state, key) {
    editing = state;
    confirming = '';
    focusNext = key;
    render();
  }

  // Close the editor; the focus goes back to the button that opened it.
  function closeEditor() {
    if (!editing) return;
    focusNext = (editing.kind === 'bookmark' ? 'edit:' : editing.kind === 'rename' ? 'rename:' : 'new:') + editing.id;
    editing = null;
    render();
  }

  // `done` for a request an editor sends: the editor closes, unless another
  // has taken its place meanwhile.
  function closing(draft) {
    return function () { if (editing === draft) closeEditor(); };
  }

  function bookmarkEditor(bookmark) {
    var draft = editing;
    var box = make('span', 'editor');
    function save() {
      ask({ op: 'edit', id: bookmark.id, title: draft.title, url: draft.url }, closing(draft));
    }
    box.appendChild(field('edit-title:' + bookmark.id, draft.title, 'Title', nameMax, '',
                          function (value) { draft.title = value; }, save));
    box.appendChild(field('edit-url:' + bookmark.id, draft.url, 'Address', urlMax, 'address',
                          function (value) { draft.url = value; }, save));
    editorButtons(box, save);
    return box;
  }

  // A folder's name, to rename it or to make a new one: `send(name, done)`
  // asks for that. An empty name is not sent.
  function nameEditor(key, send) {
    var draft = editing;
    var box = make('span', 'editor');
    function save() {
      if (draft.name.trim() === '') say('Give the folder a name.', true);
      else send(draft.name, closing(draft));
    }
    box.appendChild(field(key, draft.name, 'Folder name', nameMax, '', function (value) { draft.name = value; }, save));
    editorButtons(box, save);
    return box;
  }

  function newFolderItem(parent) {
    var li = make('li');
    var row = make('div', 'row');
    li.appendChild(row);
    row.appendChild(make('span', 'spacer'));
    row.appendChild(icon('folder'));
    row.appendChild(nameEditor('new-name:' + parent.id, function (name, done) {
      ask({ op: 'addFolder', parentId: parent.id, name: name }, done);
    }));
    return li;
  }

  // A text field of an editor: Return saves, Escape closes the editor. What
  // is typed goes to `changed` as it is typed, so that it stays as the page
  // is made again.
  function field(key, value, label, max, cls, changed, save) {
    var input = make('input', cls);
    input.type = 'text';
    input.value = value;
    if (max > 0) input.maxLength = max;
    input.placeholder = label;
    input.spellcheck = false;
    input.setAttribute('aria-label', label);
    input.setAttribute('autocomplete', 'off');
    input.setAttribute('autocorrect', 'off');
    register(input, key);
    input.addEventListener('input', function () { changed(input.value); });
    listen(input, 'keydown', function (e) {
      if (e.isComposing) return;
      if (e.key === 'Enter') {
        e.preventDefault();
        save();
      } else if (e.key === 'Escape') {
        e.preventDefault();
        closeEditor();
      }
    });
    return input;
  }

  function editorButtons(box, save) {
    var ok = button('action primary', '', save);
    ok.textContent = 'Save';
    var cancel = button('action', '', closeEditor);
    cancel.textContent = 'Cancel';
    box.appendChild(ok);
    box.appendChild(cancel);
  }

  // --- Dragging ---------------------------------------------------------------

  // Dragged with the pointer, not with the system's drag and drop, which a
  // page in a pane does not get: nothing is carried out of the page, and
  // nothing dropped from outside reaches it. A row moves once the pointer,
  // pressed on it but not on its actions, has gone DRAG_START_PX.
  var DRAG_START_PX = 4;
  var rowNodes = new WeakMap();   // each row that takes a drop, and its node
  var press = null;               // {row, node, x, y, pointer} while pressed on a row
  var swallowClick = false;       // the click ending a drag opens nothing

  function draggable(row, node) {
    listen(row, 'pointerdown', function (e) {
      if (e.button !== 0 || e.target.closest('.actions, input, select, textarea')) return;
      press = { row: row, node: node, x: e.clientX, y: e.clientY, pointer: e.pointerId };
    });
  }

  function dropTarget(row, node) {
    rowNodes.set(row, node);
  }

  // The row under the pointer that takes a drop, and where on it the node
  // dragged would go: {row, node, where}, or null.
  function dropAt(e) {
    var el = document.elementFromPoint(e.clientX, e.clientY);
    var row = el && el.closest('.row');
    var node = row && rowNodes.get(row);
    var where = node ? dropPlace(e, row, node) : '';
    return where ? { row: row, node: node, where: where } : null;
  }

  function cancelDrag() {
    press = null;
    endDrag();
  }

  document.addEventListener('pointermove', function (e) {
    if (!e.isTrusted || !press || e.pointerId !== press.pointer) return;
    if (!press.row.isConnected) { cancelDrag(); return; }   // shown again meanwhile
    if (!dragging) {
      if (Math.hypot(e.clientX - press.x, e.clientY - press.y) < DRAG_START_PX) return;
      dragging = press.node.id;
      press.row.classList.add('dragging');
      document.documentElement.classList.add('drag-active');
      try { press.row.setPointerCapture(e.pointerId); } catch (_) { }
    }
    e.preventDefault();
    var drop = dropAt(e);
    mark(drop ? drop.row : null, drop ? drop.where : '');
  });

  document.addEventListener('pointerup', function (e) {
    if (!e.isTrusted || !press || e.pointerId !== press.pointer) return;
    if (!dragging) { press = null; return; }
    var drop = dropAt(e);
    var from = places.get(dragging);
    cancelDrag();
    swallowClick = true;
    setTimeout(function () { swallowClick = false; }, 0);
    if (!drop || !from) return;
    var to = dropMove(drop.where, drop.node, from);
    move(from.node, to.folder, to.index);
  });

  document.addEventListener('pointercancel', cancelDrag);
  document.addEventListener('keydown', function (e) {
    if (dragging && e.key === 'Escape') { e.preventDefault(); cancelDrag(); }
  });
  document.addEventListener('click', function (e) {
    if (swallowClick) { e.preventDefault(); e.stopPropagation(); swallowClick = false; }
  }, true);
  // Nor does the system's drag start from a link or an image in the page.
  document.addEventListener('dragstart', function (e) { e.preventDefault(); });

  // Where a drop on `row`, `node`'s row, puts the node dragged: 'before' or
  // 'after' it, 'into' it, last, or 'first' in it (the lower part of an
  // open folder's row, just above what it holds); '' where it cannot go.
  function dropPlace(e, row, node) {
    var from = dragging ? places.get(dragging) : null;
    if (!from || from.node === node || within(node, from.node)) return '';
    if (node === root) return 'into';
    var box = row.getBoundingClientRect();
    var y = (e.clientY - box.top) / box.height;
    if (node.type !== 'folder') return y < 0.5 ? 'before' : 'after';
    if (y < 0.25) return 'before';
    if (y <= 0.75) return 'into';
    return expanded.has(node.id) ? 'first' : 'after';
  }

  // Whether `node` is in `folder`, at any depth.
  function within(node, folder) {
    for (var at = places.get(node.id); at && at.parent; at = places.get(at.parent.id))
      if (at.parent === folder) return true;
    return false;
  }

  // The folder and index (moveNode's: the place once the node has left its
  // own) of a drop at `where` by `node`.
  function dropMove(where, node, from) {
    if (where === 'into') return { folder: node };
    if (where === 'first') return { folder: node, index: 0 };
    var at = places.get(node.id);
    var index = at.index + (where === 'after' ? 1 : 0);
    if (from.parent === at.parent && from.index < index) index--;
    return { folder: at.parent, index: index };
  }

  function mark(row, where) {
    if (marked) marked.classList.remove('drop-before', 'drop-after', 'drop-into');
    marked = row;
    if (row) row.classList.add(where === 'before' ? 'drop-before' : where === 'into' ? 'drop-into' : 'drop-after');
  }

  function endDrag() {
    dragging = '';
    mark(null);
    document.documentElement.classList.remove('drag-active');
    var source = treeBox.querySelector('.dragging');
    if (source) source.classList.remove('dragging');
  }

  // --- Elements ---------------------------------------------------------------

  function make(tag, cls, text) {
    var el = document.createElement(tag);
    if (cls) el.className = cls;
    if (text !== undefined) {
      el.textContent = text;
      if (cls === 'name') el.dir = 'auto';
    }
    return el;
  }

  function register(el, key) {
    keyOf.set(el, key);
    byKey.set(key, el);
  }

  function button(cls, key, fn) {
    var b = make('button', cls);
    b.type = 'button';
    if (key) register(b, key);
    listen(b, 'click', fn);
    return b;
  }

  // One of a row's actions, `text` on it, read out as `label` and the
  // node's name; found again as `name`:id.
  function action(text, label, name, node, fn, cls) {
    var b = button('action' + (cls ? ' ' + cls : ''), name + ':' + node.id, fn);
    b.textContent = text;
    b.setAttribute('aria-label', label + ': ' + nameOf(node));
    if (text !== label) b.title = label;
    return b;
  }

  function icon(name) {
    var shape = ICONS[name];
    var svg = document.createElementNS(SVG, 'svg');
    svg.setAttribute('class', 'icon ' + name);
    svg.setAttribute('viewBox', '0 0 ' + shape[0] + ' ' + shape[0]);
    svg.setAttribute('aria-hidden', 'true');
    var path = document.createElementNS(SVG, 'path');
    path.setAttribute('d', shape[1]);
    svg.appendChild(path);
    return svg;
  }

  function nameOf(node) {
    if (node === root) return rootName;
    return node.type === 'folder' ? node.name : node.title || shortUrl(node.url);
  }

  // An address as the address field shows it: without "https://", "www."
  // and a lone trailing "/".
  function shortUrl(url) {
    return url.replace(/^https:\/\/(www\.)?/i, '').replace(/^([^\/?#]+)\/$/, '$1');
  }

  // --- The page's comings and goings ------------------------------------------

  // Going: nothing more is asked or shown, and the bookmarks leave the page,
  // which the back-forward cache may keep. Shown again from that cache:
  // they are asked for again, and the page waits again before it answers.
  window.addEventListener('pagehide', function (e) {
    if (!e.isTrusted || !started) return;
    gone = true;
    root = null;
    cancelDrag();
    treeBox.replaceChildren();
    say('');
  });
  window.addEventListener('pageshow', function (e) {
    if (!e.isTrusted || !e.persisted || !started) return;
    gone = false;
    armedAt = Infinity;
    ask({ op: 'load' });
  });

  window.refreshBookmarks = function () {
    if (started) ask({ op: 'load' });
  };

  function start() {
    treeBox = document.getElementById('tree');
    statusBox = document.getElementById('status');
    if (!treeBox || !statusBox) return;
    started = true;
    // Close: back to the page the manager was opened from.
    var close = document.getElementById('close');
    if (close) listen(close, 'click', function () { ask({ op: 'close' }); });
    loadExpanded();
    ask({ op: 'load' });
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start, { once: true });
  else start();
})();
