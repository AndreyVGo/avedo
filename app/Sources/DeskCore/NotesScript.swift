import Foundation

public enum NotesScript {
    public static let source = #"""
    ObjC.import('Foundation');

    function run(argv) {
      function arg(i) { return String(argv[i] || ''); }
      const op = arg(0);
      if (op === 'ping') return 'pong';
      const Notes = Application('Notes');
      if (op === 'load') return loadOp(Notes);
      if (op === 'index') return indexOp(Notes);
      if (op === 'read') return readNoteOp(Notes, arg(1));
      if (op === 'create') return createNoteOp(Notes);
      if (op === 'show') return showNoteOp(Notes, arg(1));
      if (op === 'update') return updateNoteOp(Notes);
      if (op === 'delete') return deleteNoteOp(Notes, arg(1));
      if (op === 'move') return moveNoteOp(Notes, arg(1), arg(2));
      if (op === 'createFolder') return createFolderOp(Notes);
      if (op === 'ensureFolder') return ensureFolderOp(Notes);
      if (op === 'renameFolder') return renameFolderOp(Notes);
      return '';
    }

    function stdinText() {
      const data = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
      if (!data || data.length === 0) return '';
      const text = $.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding);
      return text ? ObjC.unwrap(text) : '';
    }

    function timeOf(value) {
      try {
        if (value === null || value === undefined) return 0;
        if (typeof value.getTime === 'function') {
          const t = value.getTime();
          return isNaN(t) ? 0 : t / 1000;
        }
        const t = new Date(value).getTime();
        return isNaN(t) ? 0 : t / 1000;
      } catch (error) {
        return 0;
      }
    }

    function folderRecord(folder, accountName, parentID) {
      const rec = {
        id: '',
        account: accountName || '',
        name: '',
        parentID: parentID || ''
      };
      try { rec.id = String(folder.id() || ''); } catch (error) { rec.id = ''; }
      if (!rec.id) return null;
      try { rec.name = String(folder.name() || ''); } catch (error) { rec.name = ''; }
      return rec;
    }

    function noteRecord(note, folderRec) {
      const rec = {
        id: '',
        folderID: folderRec ? folderRec.id : '',
        account: folderRec ? folderRec.account : '',
        folderName: folderRec ? folderRec.name : '',
        title: '',
        created: 0,
        modified: 0,
        protected: false
      };
      try { rec.id = String(note.id() || ''); } catch (error) { rec.id = ''; }
      try { rec.title = String(note.name() || ''); } catch (error) { rec.title = ''; }
      try { rec.created = timeOf(note.creationDate()); } catch (error) { rec.created = 0; }
      try { rec.modified = timeOf(note.modificationDate()); } catch (error) { rec.modified = 0; }
      try { rec.protected = Boolean(note.passwordProtected()); } catch (error) { rec.protected = false; }
      return rec;
    }

    function plainOf(note) {
      let text = '';
      try { text = String(note.plaintext() || ''); } catch (error) { text = ''; }
      if (!text) {
        try { text = String(note.body() || ''); } catch (error2) { text = ''; }
      }
      return text;
    }

    function htmlOf(note) {
      try { return String(note.body() || ''); } catch (error) { return ''; }
    }

    function clipText(value, limit) {
      const text = String(value === null || value === undefined ? '' : value);
      return text.length > limit ? text.slice(0, limit) : text;
    }

    function attachmentItemsOf(note) {
      const result = [];
      let items = [];
      try {
        items = note.attachments() || [];
      } catch (error) {
        return result;
      }
      if (!items || typeof items.length !== 'number') return result;
      for (let i = 0; i < items.length; i++) {
        const item = items[i];
        if (!item) continue;
        const rec = {
          id: '',
          name: '',
          contentIdentifier: '',
          contentType: '',
          url: ''
        };
        try { rec.id = clipText(item.id(), 256); } catch (error) { rec.id = ''; }
        try { rec.name = clipText(item.name(), 512); } catch (error) { rec.name = ''; }
        try { rec.contentIdentifier = clipText(item.contentIdentifier(), 512); } catch (error) { rec.contentIdentifier = ''; }
        try { rec.contentType = clipText(item.contentType(), 128); } catch (error) { rec.contentType = ''; }
        try { rec.url = clipText(item.url(), 1024); } catch (error) { rec.url = ''; }
        result.push(rec);
      }
      return result;
    }

    function accountNameOf(account) {
      try { return String(account.name() || ''); } catch (error) { return ''; }
    }

    function defaultFolderOf(account) {
      try { return account.defaultFolder(); } catch (error) { return null; }
    }

    function collectNotes(folder, folderRec, notes, seen) {
      let items = [];
      try { items = folder.notes() || []; } catch (error) { items = []; }
      for (let i = 0; i < items.length; i++) {
        if (notes.length >= 5000) return;
        const note = items[i];
        let id = '';
        try { id = String(note.id() || ''); } catch (error) { id = ''; }
        if (!id || seen.notes[id]) continue;
        seen.notes[id] = true;
        notes.push(noteRecord(note, folderRec));
      }
    }

    function walkFolder(folder, accountName, parentID, folders, notes, seen, depth) {
      if (depth > 8 || notes.length >= 5000) return;
      const rec = folderRecord(folder, accountName, parentID);
      if (!rec || seen.folders[rec.id]) return;
      seen.folders[rec.id] = true;
      folders.push(rec);
      collectNotes(folder, rec, notes, seen);
      let nested = [];
      try { nested = folder.folders() || []; } catch (error) { nested = []; }
      for (let i = 0; i < nested.length; i++) {
        walkFolder(nested[i], accountName, rec.id, folders, notes, seen, depth + 1);
      }
    }

    function walkFoldersOnly(folder, accountName, parentID, folders, notes, seen, depth) {
      if (depth > 8 || notes.length >= 5000) return;
      const rec = folderRecord(folder, accountName, parentID);
      if (!rec || seen.folders[rec.id]) return;
      seen.folders[rec.id] = true;
      folders.push(rec);
      let ids = [];
      try { ids = folder.notes.id() || []; } catch (error) { ids = []; }
      if (!ids || !ids.length) ids = [];
      if (ids.length) {
        let names = [], created = [], modified = [], prot = [];
        try { names = folder.notes.name() || []; } catch (error) { names = []; }
        try { created = folder.notes.creationDate() || []; } catch (error) { created = []; }
        try { modified = folder.notes.modificationDate() || []; } catch (error) { modified = []; }
        try { prot = folder.notes.passwordProtected() || []; } catch (error) { prot = []; }
        for (let i = 0; i < ids.length && notes.length < 5000; i++) {
          const id = String(ids[i] || '');
          if (!id || seen.notes[id]) continue;
          seen.notes[id] = true;
          notes.push({
            id: id,
            folderID: rec.id,
            account: rec.account,
            folderName: rec.name,
            title: String(names[i] || ''),
            created: timeOf(created[i]),
            modified: timeOf(modified[i]),
            protected: Boolean(prot[i])
          });
        }
      }
      let nested = [];
      try { nested = folder.folders() || []; } catch (error) { nested = []; }
      for (let i = 0; i < nested.length; i++) {
        walkFoldersOnly(nested[i], accountName, rec.id, folders, notes, seen, depth + 1);
      }
    }

    function loadOp(Notes) {
      const folders = [];
      const notes = [];
      const seen = { folders: {}, notes: {} };
      let accounts = [];
      try { accounts = Notes.accounts() || []; } catch (error) { accounts = []; }
      for (let a = 0; a < accounts.length; a++) {
        const account = accounts[a];
        const accountName = accountNameOf(account);
        const defaultFolder = defaultFolderOf(account);
        if (defaultFolder) {
          walkFoldersOnly(defaultFolder, accountName, '', folders, notes, seen, 0);
        }
        let list = [];
        try { list = account.folders() || []; } catch (error) { list = []; }
        for (let f = 0; f < list.length; f++) {
          walkFoldersOnly(list[f], accountName, '', folders, notes, seen, 0);
        }
      }
      const known = {};
      for (let i = 0; i < folders.length; i++) known[folders[i].id] = folders[i];
      for (let i = 0; i < notes.length; i++) {
        const folder = known[notes[i].folderID];
        if (folder) notes[i].folderName = folder.name;
      }
      return JSON.stringify({ folders: folders, notes: notes });
    }

    function findInFolder(folder, accountName, parentID, noteID, depth, seen) {
      if (depth > 8) return null;
      const rec = folderRecord(folder, accountName, parentID);
      if (!rec || seen[rec.id]) return null;
      seen[rec.id] = true;
      let items = [];
      try { items = folder.notes() || []; } catch (error) { items = []; }
      for (let i = 0; i < items.length; i++) {
        const note = items[i];
        let id = '';
        try { id = String(note.id() || ''); } catch (error) { id = ''; }
        if (id && id === noteID) return { note: note, folder: rec };
      }
      let nested = [];
      try { nested = folder.folders() || []; } catch (error) { nested = []; }
      for (let j = 0; j < nested.length; j++) {
        const hit = findInFolder(nested[j], accountName, rec.id, noteID, depth + 1, seen);
        if (hit) return hit;
      }
      return null;
    }

    function findNote(Notes, noteID) {
      const wanted = String(noteID || '');
      if (!wanted) return null;
      try {
        const hits = Notes.notes.whose({ id: wanted })();
        if (hits && hits.length) {
          const note = hits[0];
          let folderRec = { id: '', account: '', name: '', parentID: '' };
          try {
            const f = note.container();
            if (f) {
              let fid = '', fname = '', accountName = '';
              try { fid = String(f.id() || ''); } catch (error) {}
              try { fname = String(f.name() || ''); } catch (error) {}
              try {
                const c = f.container();
                if (c) accountName = String(c.name() || '');
              } catch (error) {}
              if (fid || fname) {
                folderRec = { id: fid, account: accountName, name: fname, parentID: '' };
              }
            }
          } catch (error) {}
          return { note: note, folder: folderRec };
        }
      } catch (error) {}
      const seen = {};
      let accounts = [];
      try { accounts = Notes.accounts() || []; } catch (error) { accounts = []; }
      for (let a = 0; a < accounts.length; a++) {
        const account = accounts[a];
        const accountName = accountNameOf(account);
        const defaultFolder = defaultFolderOf(account);
        if (defaultFolder) {
          const hit = findInFolder(defaultFolder, accountName, '', wanted, 0, seen);
          if (hit) return hit;
        }
        let list = [];
        try { list = account.folders() || []; } catch (error) { list = []; }
        for (let f = 0; f < list.length; f++) {
          const hit = findInFolder(list[f], accountName, '', wanted, 0, seen);
          if (hit) return hit;
        }
        let direct = [];
        try { direct = account.notes() || []; } catch (error) { direct = []; }
        for (let i = 0; i < direct.length; i++) {
          const note = direct[i];
          let id = '';
          try { id = String(note.id() || ''); } catch (error) { id = ''; }
          if (id === wanted) {
            const rec = folderRecord(defaultFolder, accountName, '') || {
              id: '__account__' + accountName,
              account: accountName,
              name: accountName,
              parentID: ''
            };
            return { note: note, folder: rec };
          }
        }
      }
      return null;
    }

    function readNoteOp(Notes, noteID) {
      const hit = findNote(Notes, noteID);
      if (!hit) return '';
      const rec = noteRecord(hit.note, hit.folder);
      rec.plaintext = plainOf(hit.note);
      rec.html = htmlOf(hit.note);
      const items = rec.protected ? [] : attachmentItemsOf(hit.note);
      rec.attachments = items.length;
      rec.attachmentItems = items;
      return JSON.stringify(rec);
    }

    function findFolderIn(folder, accountName, parentID, folderID, depth, seen) {
      if (depth > 8) return null;
      const rec = folderRecord(folder, accountName, parentID);
      if (!rec || seen[rec.id]) return null;
      seen[rec.id] = true;
      if (rec.id === folderID) return { folder: folder, folderRec: rec };
      let nested = [];
      try { nested = folder.folders() || []; } catch (error) { nested = []; }
      for (let j = 0; j < nested.length; j++) {
        const hit = findFolderIn(nested[j], accountName, rec.id, folderID, depth + 1, seen);
        if (hit) return hit;
      }
      return null;
    }

    function findFolder(Notes, folderID) {
      const wanted = String(folderID || '');
      if (!wanted) return null;
      const seen = {};
      let accounts = [];
      try { accounts = Notes.accounts() || []; } catch (error) { accounts = []; }
      for (let a = 0; a < accounts.length; a++) {
        const account = accounts[a];
        const accountName = accountNameOf(account);
        const defaultFolder = defaultFolderOf(account);
        if (defaultFolder) {
          const hit = findFolderIn(defaultFolder, accountName, '', wanted, 0, seen);
          if (hit) return hit;
        }
        let list = [];
        try { list = account.folders() || []; } catch (error) { list = []; }
        for (let f = 0; f < list.length; f++) {
          const hit = findFolderIn(list[f], accountName, '', wanted, 0, seen);
          if (hit) return hit;
        }
      }
      return null;
    }

    function firstFolder(Notes) {
      let accounts = [];
      try { accounts = Notes.accounts() || []; } catch (error) { accounts = []; }
      for (let a = 0; a < accounts.length; a++) {
        const account = accounts[a];
        const accountName = accountNameOf(account);
        const defaultFolder = defaultFolderOf(account);
        if (defaultFolder) {
          const rec = folderRecord(defaultFolder, accountName, '');
          if (rec) return { folder: defaultFolder, folderRec: rec };
        }
        let list = [];
        try { list = account.folders() || []; } catch (error) { list = []; }
        for (let f = 0; f < list.length; f++) {
          const rec = folderRecord(list[f], accountName, '');
          if (rec) return { folder: list[f], folderRec: rec };
        }
      }
      return null;
    }

    function indexOp(Notes) {
      let payload = {};
      try { payload = JSON.parse(stdinText() || '{}') || {}; } catch (error) { payload = {}; }
      const folderID = String(payload.folderID || '');
      let offset = parseInt(String(payload.offset === undefined ? '0' : payload.offset), 10);
      if (isNaN(offset) || offset < 0) offset = 0;
      let limit = parseInt(String(payload.limit === undefined ? '200' : payload.limit), 10);
      if (isNaN(limit) || limit <= 0) limit = 200;
      if (limit > 500) limit = 500;
      const hit = findFolder(Notes, folderID);
      if (!hit) return JSON.stringify({ ok: false, total: 0, notes: [] });
      let ids = [], names = [], modified = [], plain = [], prot = [];
      try { ids = hit.folder.notes.id() || []; } catch (error) { ids = []; }
      try { names = hit.folder.notes.name() || []; } catch (error) { names = []; }
      try { modified = hit.folder.notes.modificationDate() || []; } catch (error) { modified = []; }
      try { plain = hit.folder.notes.plaintext() || []; } catch (error) { plain = []; }
      try { prot = hit.folder.notes.passwordProtected() || []; } catch (error) { prot = []; }
      if (!ids || typeof ids.length !== 'number') ids = [];
      if (!names || typeof names.length !== 'number') names = [];
      if (!modified || typeof modified.length !== 'number') modified = [];
      if (!plain || typeof plain.length !== 'number') plain = [];
      if (!prot || typeof prot.length !== 'number') prot = [];
      const total = ids.length;
      const start = Math.min(offset, total);
      const end = Math.min(total, start + limit);
      const notes = [];
      for (let i = start; i < end; i++) {
        const id = String(ids[i] || '');
        if (!id) continue;
        let locked = false;
        try { locked = Boolean(prot[i]); } catch (error) { locked = false; }
        let body = '';
        if (!locked) {
          try { body = String(plain[i] || ''); } catch (error) { body = ''; }
          if (body.length > 40000) body = body.slice(0, 40000);
        }
        let title = '';
        try { title = String(names[i] || ''); } catch (error) { title = ''; }
        notes.push({
          id: id,
          title: title,
          modified: timeOf(modified[i]),
          protected: locked,
          body: body
        });
      }
      return JSON.stringify({ ok: true, total: total, notes: notes });
    }

    function createNoteOp(Notes) {
      let payload = {};
      try { payload = JSON.parse(stdinText() || '{}') || {}; } catch (error) { payload = {}; }
      const title = String(payload.title || '');
      const html = String(payload.html || '');
      const folderID = String(payload.folderID || '');
      if (!title) return '';
      let target = null;
      if (folderID) target = findFolder(Notes, folderID);
      if (!target) target = firstFolder(Notes);
      if (!target) return '';
      let made = null;
      try {
        made = Notes.make({
          new: 'note',
          at: target.folder,
          withProperties: { name: title, body: html }
        });
      } catch (error) {
        made = null;
      }
      if (made && typeof made.length === 'number' && !made.id) {
        try { if (made.length > 0) made = made[0]; } catch (error) {}
      }
      if (!made) {
        try {
          target.folder.notes.push(Notes.Note({ name: title, body: html }));
          const items = target.folder.notes() || [];
          if (items.length > 0) made = items[items.length - 1];
        } catch (error2) {
          made = null;
        }
      }
      if (!made) return '';
      let rec = noteRecord(made, target.folderRec);
      if (!rec.id) {
        try {
          const items = target.folder.notes() || [];
          for (let i = items.length - 1; i >= 0; i--) {
            let t = '';
            try { t = String(items[i].name() || ''); } catch (error) { t = ''; }
            let nid = '';
            try { nid = String(items[i].id() || ''); } catch (error2) { nid = ''; }
            if (nid && t === title) {
              made = items[i];
              rec = noteRecord(made, target.folderRec);
              break;
            }
          }
        } catch (error) {}
      }
      if (!rec.id) return '';
      rec.plaintext = plainOf(made);
      rec.html = html;
      return JSON.stringify(rec);
    }

    function showNoteOp(Notes, noteID) {
      const hit = findNote(Notes, noteID);
      if (!hit) return '';
      try { Notes.show(hit.note); } catch (error) { return ''; }
      try { Notes.activate(); } catch (error) {}
      return 'true';
    }

    function setNoteName(note, title) {
      try {
        note.name = title;
      } catch (error) {
        try {
          const field = note.name;
          if (field && typeof field.set === 'function') field.set(title);
        } catch (error2) {}
      }
      try {
        const current = String(note.name() || '');
        if (current === title) return true;
      } catch (error3) {}
      try {
        const field = note.name;
        if (field && typeof field.set === 'function') {
          field.set(title);
          return true;
        }
      } catch (error4) {}
      return false;
    }

    function setNoteBody(note, html) {
      try {
        note.body = html;
        return true;
      } catch (error) {
        try {
          const field = note.body;
          if (field && typeof field.set === 'function') {
            field.set(html);
            return true;
          }
        } catch (error2) {}
      }
      return false;
    }

    function updateNoteOp(Notes) {
      let payload = {};
      try { payload = JSON.parse(stdinText() || '{}') || {}; } catch (error) { payload = {}; }
      const noteID = String(payload.id || '');
      const title = String(payload.title || '');
      const html = String(payload.html || '');
      if (!noteID) return '';
      const hit = findNote(Notes, noteID);
      if (!hit) return '';
      let locked = false;
      try { locked = Boolean(hit.note.passwordProtected()); } catch (error) { locked = false; }
      if (locked) return '';
      if (title && !setNoteName(hit.note, title)) return '';
      if (html && !setNoteBody(hit.note, html)) return '';
      const rec = noteRecord(hit.note, hit.folder);
      if (!rec.id) return '';
      rec.plaintext = plainOf(hit.note);
      rec.html = htmlOf(hit.note);
      return JSON.stringify(rec);
    }

    function deleteNoteOp(Notes, noteID) {
      const wanted = String(noteID || '');
      if (!wanted) return '';
      const hit = findNote(Notes, wanted);
      if (!hit) return '';
      let removed = false;
      try {
        Notes.delete(hit.note);
        removed = true;
      } catch (error) {
        removed = false;
      }
      if (!removed) {
        try {
          hit.note.delete();
          removed = true;
        } catch (error2) {
          removed = false;
        }
      }
      return removed ? 'true' : '';
    }

    function moveNoteOp(Notes, noteID, folderID) {
      const wantedNote = String(noteID || '');
      const wantedFolder = String(folderID || '');
      if (!wantedNote || !wantedFolder) return '';
      const hit = findNote(Notes, wantedNote);
      if (!hit) return '';
      const target = findFolder(Notes, wantedFolder);
      if (!target) return '';
      let moved = false;
      try {
        Notes.move(hit.note, { to: target.folder });
        moved = true;
      } catch (error) {
        moved = false;
      }
      if (!moved) {
        try {
          hit.note.move({ to: target.folder });
          moved = true;
        } catch (error2) {
          moved = false;
        }
      }
      if (!moved) return '';
      const rec = noteRecord(hit.note, target.folderRec);
      if (!rec.id) return '';
      return JSON.stringify(rec);
    }

    function folderListOf(container) {
      try { return container.folders() || []; } catch (error) { return []; }
    }

    function findChildFolderByName(parent, name, accountName, parentID) {
      const list = folderListOf(parent);
      for (let i = 0; i < list.length; i++) {
        let title = '';
        try { title = String(list[i].name() || ''); } catch (error) { title = ''; }
        if (title !== name) continue;
        const rec = folderRecord(list[i], accountName, parentID);
        if (rec && rec.id) return { folder: list[i], folderRec: rec };
      }
      return null;
    }

    function ensureFolderOp(Notes) {
      let payload = {};
      try { payload = JSON.parse(stdinText() || '{}') || {}; } catch (error) { payload = {}; }
      const name = String(payload.name || '').trim();
      const parentID = String(payload.parentID || '');
      const accountWanted = String(payload.account || '');
      if (!name) return '';
      let accounts = [];
      try { accounts = Notes.accounts() || []; } catch (error) { accounts = []; }
      if (!accounts || !accounts.length) return '';

      if (parentID) {
        const parentHit = findFolder(Notes, parentID);
        if (!parentHit) return '';
        const accountName = parentHit.folderRec.account || '';
        const existing = findChildFolderByName(parentHit.folder, name, accountName, parentID);
        if (existing) return JSON.stringify(existing.folderRec);
        let made = null;
        try {
          made = Notes.make({
            new: 'folder',
            at: parentHit.folder,
            withProperties: { name: name }
          });
        } catch (error) {
          made = null;
        }
        if (made && typeof made.length === 'number' && !made.id) {
          try { if (made.length > 0) made = made[0]; } catch (error) {}
        }
        if (!made) {
          try {
            parentHit.folder.folders.push(Notes.Folder({ name: name }));
            const items = folderListOf(parentHit.folder);
            if (items.length) made = items[items.length - 1];
          } catch (error2) {
            made = null;
          }
        }
        let rec = null;
        if (made) {
          rec = folderRecord(made, accountName, parentID);
          if (!rec || !rec.id) rec = null;
        }
        if (!rec) {
          const found = findChildFolderByName(parentHit.folder, name, accountName, parentID);
          if (found) rec = found.folderRec;
        }
        if (!rec) return '';
        return JSON.stringify(rec);
      }

      let account = null;
      let accountName = '';
      if (accountWanted) {
        for (let i = 0; i < accounts.length; i++) {
          const candidate = accountNameOf(accounts[i]);
          if (candidate === accountWanted) {
            account = accounts[i];
            accountName = candidate;
            break;
          }
        }
      }
      if (!account) {
        account = accounts[0];
        accountName = accountNameOf(account);
      }
      const existing = findChildFolderByName(account, name, accountName, '');
      if (existing) return JSON.stringify(existing.folderRec);
      let made = null;
      try {
        made = Notes.make({
          new: 'folder',
          at: account,
          withProperties: { name: name }
        });
      } catch (error) {
        made = null;
      }
      if (made && typeof made.length === 'number' && !made.id) {
        try { if (made.length > 0) made = made[0]; } catch (error) {}
      }
      if (!made) {
        try {
          account.folders.push(Notes.Folder({ name: name }));
          const items = folderListOf(account);
          if (items.length) made = items[items.length - 1];
        } catch (error2) {
          made = null;
        }
      }
      let rec = null;
      if (made) {
        rec = folderRecord(made, accountName, '');
        if (!rec || !rec.id) rec = null;
      }
      if (!rec) {
        const found = findChildFolderByName(account, name, accountName, '');
        if (found) rec = found.folderRec;
      }
      if (!rec) return '';
      return JSON.stringify(rec);
    }

    function setFolderName(folder, name) {
      try {
        folder.name = name;
        return true;
      } catch (error) {}
      try {
        const field = folder.name;
        if (field && typeof field.set === 'function') {
          field.set(name);
          return true;
        }
      } catch (error2) {}
      return false;
    }

    function renameFolderOp(Notes) {
      let payload = {};
      try { payload = JSON.parse(stdinText() || '{}') || {}; } catch (error) { payload = {}; }
      const folderID = String(payload.id || '');
      const name = String(payload.name || '').trim();
      if (!folderID || !name) return '';
      const hit = findFolder(Notes, folderID);
      if (!hit) return '';
      let current = '';
      try { current = String(hit.folder.name() || ''); } catch (error) { current = ''; }
      if (current !== name) setFolderName(hit.folder, name);
      let after = '';
      try { after = String(hit.folder.name() || ''); } catch (error2) { after = ''; }
      if (after !== name) return '';
      const rec = folderRecord(hit.folder, hit.folderRec.account, hit.folderRec.parentID);
      if (!rec || !rec.id) return '';
      rec.name = after;
      return JSON.stringify(rec);
    }

    function createFolderOp(Notes) {
      let payload = {};
      try { payload = JSON.parse(stdinText() || '{}') || {}; } catch (error) { payload = {}; }
      const name = String(payload.name || '');
      const accountWanted = String(payload.account || '');
      if (!name) return '';
      let accounts = [];
      try { accounts = Notes.accounts() || []; } catch (error) { accounts = []; }
      if (!accounts || !accounts.length) return '';
      let account = null;
      let accountName = '';
      if (accountWanted) {
        for (let i = 0; i < accounts.length; i++) {
          const candidate = accountNameOf(accounts[i]);
          if (candidate === accountWanted) {
            account = accounts[i];
            accountName = candidate;
            break;
          }
        }
      }
      if (!account) {
        account = accounts[0];
        accountName = accountNameOf(account);
      }
      let made = null;
      try {
        made = Notes.make({
          new: 'folder',
          at: account,
          withProperties: { name: name }
        });
      } catch (error) {
        made = null;
      }
      if (made && typeof made.length === 'number' && !made.id) {
        try { if (made.length > 0) made = made[0]; } catch (error) {}
      }
      if (!made) {
        try {
          account.folders.push(Notes.Folder({ name: name }));
          const items = account.folders() || [];
          if (items.length) made = items[items.length - 1];
        } catch (error2) {
          made = null;
        }
      }
      if (!made) return '';
      let rec = folderRecord(made, accountName, '');
      if (!rec || !rec.id) {
        try {
          const items = account.folders() || [];
          for (let i = items.length - 1; i >= 0; i--) {
            let title = '';
            try { title = String(items[i].name() || ''); } catch (error) { title = ''; }
            if (title === name) {
              rec = folderRecord(items[i], accountName, '');
              if (rec && rec.id) break;
            }
          }
        } catch (error) {}
      }
      if (!rec || !rec.id) return '';
      return JSON.stringify(rec);
    }
    """#

    public static func createPayload(title: String, html: String, folderID: String?) -> String {
        let payload: [String: String] = [
            "title": title,
            "html": html,
            "folderID": folderID ?? "",
        ]
        return jsonString(payload)
    }

    public static func updatePayload(id: String, title: String, html: String?) -> String {
        var payload: [String: String] = [
            "id": id,
            "title": title,
        ]
        if let html {
            payload["html"] = html
        }
        return jsonString(payload)
    }

    public static func folderPayload(name: String, account: String?) -> String {
        let payload: [String: String] = [
            "name": name,
            "account": account ?? "",
        ]
        return jsonString(payload)
    }

    public static func ensureFolderPayload(account: String?, parentID: String?, name: String) -> String {
        let payload: [String: String] = [
            "account": account ?? "",
            "parentID": parentID ?? "",
            "name": name,
        ]
        return jsonString(payload)
    }

    public static func renameFolderPayload(id: String, name: String) -> String {
        let payload: [String: String] = [
            "id": id,
            "name": name,
        ]
        return jsonString(payload)
    }

    public static func indexPayload(folderID: String, offset: Int, limit: Int) -> String {
        let payload: [String: Any] = [
            "folderID": folderID,
            "offset": offset,
            "limit": limit,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    private static func jsonString(_ payload: [String: String]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }
}

public protocol NotesScriptRunning: Sendable {
    func run(operation: String, arguments: [String], input: String, timeout: TimeInterval) -> String?
}

public struct NotesScriptRunner: NotesScriptRunning {
    public init() {}

    public func run(
        operation: String,
        arguments: [String] = [],
        input: String = "",
        timeout: TimeInterval = 60
    ) -> String? {
        let url: URL
        do {
            url = try Self.scriptFile()
        } catch {
            return nil
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", url.path, operation] + arguments
        let inputPipe = Pipe()
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        let output = NotesDataBox()
        let exited = DispatchSemaphore(value: 0)
        let outputDone = DispatchSemaphore(value: 0)
        let errorDone = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do {
            try process.run()
        } catch {
            return nil
        }
        DispatchQueue.global(qos: .userInitiated).async {
            output.data = outputPipe.fileHandleForReading.readDataToEndOfFile()
            outputDone.signal()
        }
        DispatchQueue.global(qos: .utility).async {
            _ = errorPipe.fileHandleForReading.readDataToEndOfFile()
            errorDone.signal()
        }
        if let data = input.data(using: .utf8), !data.isEmpty {
            DispatchQueue.global(qos: .utility).async {
                try? inputPipe.fileHandleForWriting.write(contentsOf: data)
                try? inputPipe.fileHandleForWriting.close()
            }
        } else {
            try? inputPipe.fileHandleForWriting.close()
        }
        let deadline = DispatchTime.now() + timeout
        var timedOut = false
        if exited.wait(timeout: deadline) == .timedOut {
            timedOut = true
            process.terminate()
            if exited.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = exited.wait(timeout: .now() + 1)
            }
        }
        defer {
            try? outputPipe.fileHandleForReading.close()
            try? errorPipe.fileHandleForReading.close()
        }
        if outputDone.wait(timeout: .now() + 2) == .timedOut { return nil }
        _ = errorDone.wait(timeout: .now() + 0.2)
        if timedOut { return nil }
        guard process.terminationStatus == 0 else { return nil }
        return String(data: output.data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func scriptFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("desk-notes.js")
        let data = Data(NotesScript.source.utf8)
        let existing = try? Data(contentsOf: url)
        if existing != data {
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
        return url
    }
}

public actor NotesScriptQueue {
    private let runner: any NotesScriptRunning
    private var tail: Task<String?, Never>?

    public init(runner: any NotesScriptRunning = NotesScriptRunner()) {
        self.runner = runner
    }

    public func run(
        operation: String,
        arguments: [String] = [],
        input: String = "",
        timeout: TimeInterval = 60
    ) async -> String? {
        let previous = tail
        let runner = self.runner
        let task = Task.detached(priority: .userInitiated) { () -> String? in
            _ = await previous?.value
            return runner.run(operation: operation, arguments: arguments, input: input, timeout: timeout)
        }
        tail = task
        return await task.value
    }
}

private final class NotesDataBox: @unchecked Sendable {
    var data = Data()
}
