import Foundation

public enum MailScript {
    public static let source = #"""
    ObjC.import('Foundation');

    function run(argv) {
      function arg(i) { return String(argv[i] || ''); }
      const op = arg(0);
      if (op === 'ping') return ping();
      const Mail = Application('Mail');
      if (op === 'load') return load(Mail, arg(1), arg(2));
      if (op === 'letter') return letter(Mail, arg(1), arg(2), arg(3));
      if (op === 'reply') return reply(Mail, arg(1), arg(2), arg(3));
      if (op === 'replyAll') return reply(Mail, arg(1), arg(2), arg(3), true);
      if (op === 'forward') return forward(Mail, arg(1), arg(2), arg(3));
      if (op === 'compose') return compose(Mail);
      if (op === 'write') return write(Mail, arg(1));
      if (op === 'send') return send(Mail, arg(1));
      if (op === 'setRead') return setRead(Mail, arg(1), arg(2), arg(3), arg(4) === '1');
      if (op === 'setFlagged') return setFlagged(Mail, arg(1), arg(2), arg(3), arg(4) === '1');
      if (op === 'flagColor') return setFlagIndex(Mail, arg(1), arg(2), arg(3), arg(4) || '-1');
      if (op === 'remove') return removeMessage(Mail, arg(1), arg(2), arg(3));
      if (op === 'move') return moveMessage(Mail, arg(1), arg(2), arg(3), arg(4), arg(5));
      if (op === 'markAllRead') return markAllRead(Mail, arg(1), arg(2));
      if (op === 'attachment') return saveAttachmentOp(Mail, arg(1), arg(2), arg(3), arg(4), arg(5));
      if (op === 'attach') return attachFileOp(Mail, arg(1), arg(2));
      if (op === 'signatures') return signaturesOp(Mail);
      return '';
    }

    // Проверка готовности: обращаемся к «Почте», иначе ping ничего не проверяет.
    function ping() {
      const Mail = Application('Mail');
      Mail.accounts();
      return 'pong';
    }

    function stdinText() {
      const data = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
      if (!data || data.length === 0) return '';
      const text = $.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding);
      return text ? ObjC.unwrap(text) : '';
    }

    function smartUnreadLoad(Mail) {
      const collected = collectAccounts(Mail);
      const boxes = collected.boxes;
      const letters = [];
      for (let i = 0; i < boxes.length; i++) {
        const box = boxes[i];
        if (!box.inbox) continue;
        const rows = listLetters(Mail, box);
        for (let j = 0; j < rows.length; j++) {
          const row = rows[j];
          if (row.read) continue;
          row.account = box.account;
          row.mailbox = box.name;
          letters.push(row);
        }
      }
      const synthetic = { account: '__smart_unread__', name: 'Непрочитанные', inbox: false, unread: letters.length };
      return JSON.stringify({ mailboxes: boxes, mailbox: synthetic, letters: letters, senders: collected.senders });
    }

    function load(Mail, account, name) {
      if (account === '__smart_unread__') return smartUnreadLoad(Mail);
      const collected = collectAccounts(Mail);
      const boxes = collected.boxes;
      let chosen = null;
      if (name) {
        chosen = boxes.find(box => box.account === account && box.name === name) || null;
      }
      if (!chosen) chosen = boxes.find(box => box.inbox) || boxes[0] || null;
      const letters = chosen ? listLetters(Mail, chosen) : [];
      return JSON.stringify({ mailboxes: boxes, mailbox: chosen, letters: letters, senders: collected.senders });
    }

    function collectAccounts(Mail) {
      const boxes = [];
      const senders = [];
      const seen = {};
      let inboxName = '';
      let inboxAccount = '';
      try {
        const inbox = Mail.inbox();
        inboxName = String(inbox.name());
        try { inboxAccount = String(inbox.account().name()); } catch (error) { inboxAccount = ''; }
      } catch (error) {}
      const accounts = Mail.accounts() || [];
      for (let a = 0; a < accounts.length; a++) {
        const account = accounts[a];
        let accountName = '';
        try { accountName = String(account.name() || ''); } catch (error) { accountName = ''; }
        let addrs = [];
        try { addrs = account.emailAddresses() || []; } catch (error) { addrs = []; }
        for (let i = 0; i < addrs.length; i++) {
          const address = String(addrs[i] || '').trim();
          if (!address) continue;
          const key = accountName + '\n' + address;
          if (seen[key]) continue;
          seen[key] = true;
          senders.push({ account: accountName, address: address });
        }
        let accountBoxes = [];
        try { accountBoxes = account.mailboxes() || []; } catch (error) { accountBoxes = []; }
        for (let index = 0; index < accountBoxes.length; index++) {
          const box = accountBoxes[index];
          let boxName = '';
          try { boxName = String(box.name()); } catch (error) { boxName = ''; }
          let unread = 0;
          try { unread = Number(box.unreadCount() || 0); } catch (error) { unread = 0; }
          const isInbox = (inboxName && boxName === inboxName && accountName === inboxAccount) || boxName === 'INBOX';
          boxes.push({
            account: accountName,
            name: boxName,
            inbox: isInbox,
            unread: unread
          });
        }
      }
      return { boxes: boxes, senders: senders };
    }

    function findBox(Mail, account, name) {
      if (account) {
        try { return Mail.accounts.byName(account).mailboxes.byName(name); } catch (error) {}
      }
      try { return Mail.mailboxes.byName(name); } catch (error) { return null; }
    }

    const mailListLimit = 200;

    function listLetters(Mail, chosen) {
      const box = findBox(Mail, chosen.account, chosen.name);
      if (!box) return [];
      const messages = box.messages;
      let ids = null;
      let subjects = null;
      let senders = null;
      let dates = null;
      let reads = null;
      let flags = null;
      let flagIndexes = null;
      try {
        ids = messages.id();
        subjects = messages.subject();
        senders = messages.sender();
        dates = messages.dateReceived();
        reads = messages.readStatus();
        flags = messages.flaggedStatus();
        try { flagIndexes = messages.flagIndex(); } catch (error) { flagIndexes = null; }
      } catch (error) {
        return listLettersSlow(Mail, chosen);
      }
      if (!ids || !ids.length) return [];
      let deleteds = [];
      try { deleteds = messages.deletedStatus() || []; } catch (error) { deleteds = []; }
      const rows = [];
      const limit = Math.min(ids.length, mailListLimit);
      for (let index = 0; index < limit; index++) {
        if (deleteds && index < deleteds.length && Boolean(deleteds[index])) continue;
        let received = 0;
        try {
          const value = dates ? dates[index] : null;
          const time = value && typeof value.getTime === 'function' ? value.getTime() : new Date(value).getTime();
          if (!isNaN(time)) received = Math.floor(time / 1000);
        } catch (error) {
          received = 0;
        }
        const flagged = Boolean(flags ? flags[index] : false);
        rows.push({
          id: Number(ids[index]),
          subject: String((subjects ? subjects[index] : '') || ''),
          sender: String((senders ? senders[index] : '') || ''),
          received: received,
          read: Boolean(reads ? reads[index] : false),
          flagged: flagged,
          flagIndex: flagIndexValue(flagIndexes && index < flagIndexes.length ? flagIndexes[index] : (flagged ? 1 : -1), flagged),
          deleted: false
        });
      }
      return rows;
    }

    function listLettersSlow(Mail, chosen) {
      const box = findBox(Mail, chosen.account, chosen.name);
      if (!box) return [];
      const messages = box.messages() || [];
      const rows = [];
      const limit = Math.min(messages.length, mailListLimit);
      for (let index = 0; index < limit; index++) {
        const message = messages[index];
        let deleted = false;
        try { deleted = Boolean(message.deletedStatus()); } catch (error) { deleted = false; }
        if (deleted) continue;
        rows.push(letterRow(message));
      }
      return rows;
    }

    function letterRow(message) {
      let received = 0;
      try { received = Math.floor(message.dateReceived().getTime() / 1000); } catch (error) { received = 0; }
      return {
        id: Number(message.id()),
        subject: String(message.subject() || ''),
        sender: String(message.sender() || ''),
        received: received,
        read: Boolean(message.readStatus()),
        flagged: Boolean(message.flaggedStatus()),
        flagIndex: flagIndexOf(message),
        deleted: false
      };
    }

    function flagIndexValue(raw, flagged) {
      const value = Number(raw);
      if (!isNaN(value) && value >= 0) return value;
      if (flagged === undefined) return -1;
      return flagged ? 1 : -1;
    }

    function flagIndexOf(message) {
      let flagged = false;
      try { flagged = Boolean(message.flaggedStatus()); } catch (error) { flagged = false; }
      let raw = -1;
      try { raw = message.flagIndex(); } catch (error) { raw = -1; }
      return flagIndexValue(raw, flagged);
    }

    function findMessage(Mail, account, name, id) {
      const box = findBox(Mail, account, name);
      if (!box) return null;
      try {
        const direct = box.messages.byId(Number(id));
        if (direct) {
          try { direct.id(); return direct; } catch (error) {}
        }
      } catch (error) {}
      const hits = box.messages.whose({ id: Number(id) })();
      return hits && hits.length ? hits[0] : null;
    }

    function letter(Mail, account, name, id) {
      const message = findMessage(Mail, account, name, id);
      if (!message) return '';
      const row = letterRow(message);
      let body = '';
      try { body = String(message.content() || ''); } catch (error) { body = ''; }
      row.body = body;
      let rfcID = '';
      try { rfcID = String(message.messageId() || ''); } catch (error) { rfcID = ''; }
      row.rfcID = rfcID;
      const attachments = [];
      try {
        const items = message.mailAttachments();
        for (let index = 0; index < items.length; index++) {
          const item = items[index];
          let name = '';
          let mime = '';
          let size = 0;
          let downloaded = false;
          try { name = String(item.name() || ''); } catch (error) { name = ''; }
          try { mime = String(item.mimeType() || ''); } catch (error) { mime = ''; }
          try { size = Number(item.fileSize() || 0); } catch (error) { size = 0; }
          try { downloaded = Boolean(item.downloaded()); } catch (error) { downloaded = false; }
          attachments.push({ name: name, mime: mime, size: size, downloaded: downloaded });
        }
      } catch (error) {}
      row.attachments = attachments;
      return JSON.stringify(row);
    }

    function reply(Mail, account, name, id, all) {
      const message = findMessage(Mail, account, name, id);
      if (!message) return '';
      const outgoing = Mail.reply(message, { openingWindow: false, replyToAll: all === true });
      return outgoingJSON(outgoing, all === true ? 'replyAll' : 'reply');
    }

    function forward(Mail, account, name, id) {
      const message = findMessage(Mail, account, name, id);
      if (!message) return '';
      const outgoing = Mail.forward(message, { openingWindow: false });
      return outgoingJSON(outgoing, 'forward');
    }

    function compose(Mail) {
      const outgoing = Mail.OutgoingMessage({ subject: '', content: '', visible: false });
      Mail.outgoingMessages.push(outgoing);
      return outgoingJSON(outgoing, 'compose');
    }

    function setRecipients(Mail, outgoing, key, text) {
      const parts = String(text || '').split(/[,;]/).map(function (s) { return s.trim(); }).filter(function (s) { return s.length > 0; });
      const want = parts.join(', ');
      let items = [];
      try { items = outgoing[key]() || []; } catch (error) { items = []; }
      const have = [];
      for (let i = 0; i < items.length; i++) {
        try { have.push(String(items[i].address() || '')); } catch (error) {}
      }
      if (have.join(', ') === want) return;
      for (let i = items.length - 1; i >= 0; i--) {
        try { Mail.delete(items[i]); } catch (error) {}
      }
      let left = 0;
      try { left = (outgoing[key]() || []).length; } catch (error) { left = 0; }
      if (left > 0 && have.length > 0) return;
      for (let i = 0; i < parts.length; i++) {
        try {
          if (key === 'toRecipients') outgoing.toRecipients.push(Mail.ToRecipient({ address: parts[i] }));
          else if (key === 'ccRecipients') outgoing.ccRecipients.push(Mail.CcRecipient({ address: parts[i] }));
          else if (key === 'bccRecipients') outgoing.bccRecipients.push(Mail.BccRecipient({ address: parts[i] }));
        } catch (error) {}
      }
    }

    function plainToHTML(text) {
      return String(text || '').split(/\r?\n/).map(function (line) {
        return line.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
      }).join('<br>');
    }

    function write(Mail, id) {
      const payload = JSON.parse(stdinText() || '{}');
      const outgoing = Mail.outgoingMessages.byId(Number(id));
      const kind = String(payload.kind || 'compose');
      outgoing.subject = String(payload.subject || '');
      if (payload.sender) {
        try { outgoing.sender = String(payload.sender); } catch (error) {}
      }
      if (kind !== 'forward') {
        try { outgoing.htmlContent = plainToHTML(payload.body); } catch (error) {}
      }
      setRecipients(Mail, outgoing, 'toRecipients', payload.to);
      setRecipients(Mail, outgoing, 'ccRecipients', payload.cc);
      setRecipients(Mail, outgoing, 'bccRecipients', payload.bcc);
      return outgoingJSON(outgoing, kind);
    }

    function send(Mail, id) {
      const outgoing = Mail.outgoingMessages.byId(Number(id));
      const ok = Mail.send(outgoing);
      return ok ? 'true' : 'false';
    }

    function mutateMessage(Mail, account, name, id, change) {
      const message = findMessage(Mail, account, name, id);
      if (!message) return '';
      try { change(message); } catch (error) { return ''; }
      return 'true';
    }

    function setRead(Mail, account, name, id, value) {
      return mutateMessage(Mail, account, name, id, function (message) { message.readStatus = value; });
    }

    function setFlagged(Mail, account, name, id, value) {
      return mutateMessage(Mail, account, name, id, function (message) { message.flaggedStatus = value; });
    }

    function setFlagIndex(Mail, account, name, id, index) {
      const value = Number(index);
      return mutateMessage(Mail, account, name, id, function (message) {
        if (!isNaN(value) && value >= 0) {
          message.flagIndex = value;
        } else {
          message.flaggedStatus = false;
        }
      });
    }

    function removeMessage(Mail, account, name, id) {
      return mutateMessage(Mail, account, name, id, function (message) { Mail.delete(message); });
    }

    function pathOf(path) {
      const std = Application.currentApplication();
      std.includeStandardAdditions = true;
      if (typeof Path === 'function') return Path(path);
      return path;
    }

    function saveAttachmentOp(Mail, account, name, id, index, destPath) {
      const message = findMessage(Mail, account, name, id);
      if (!message) return '';
      try {
        const items = message.mailAttachments();
        const at = Number(index);
        if (!items || at < 0 || at >= items.length) return '';
        items[at].save({ in: pathOf(destPath) });
        return 'true';
      } catch (error) {
        return '';
      }
    }

    function attachFileOp(Mail, id, path) {
      try {
        const outgoing = Mail.outgoingMessages.byId(Number(id));
        if (!outgoing) return '';
        outgoing.attachments.push(Mail.Attachment({ fileName: pathOf(path) }));
        return 'true';
      } catch (error) {
        return '';
      }
    }

    function signaturesOp(Mail) {
      const out = [];
      try {
        const sigs = Mail.signatures() || [];
        for (let i = 0; i < sigs.length; i++) {
          let name = '';
          let content = '';
          try { name = String(sigs[i].name() || ''); } catch (error) { name = ''; }
          try { content = String(sigs[i].content() || ''); } catch (error) { content = ''; }
          if (name || content) out.push({ name: name, content: content });
        }
      } catch (error) {}
      return JSON.stringify(out);
    }

    function markAllRead(Mail, account, name) {
      const box = findBox(Mail, account, name);
      if (!box) return '';
      try {
        const unread = box.messages.whose({ readStatus: false })() || [];
        for (let i = 0; i < unread.length; i++) {
          try { unread[i].readStatus = true; } catch (error) {}
        }
        return 'true';
      } catch (error) {
        return '';
      }
    }

    function moveMessage(Mail, account, name, id, targetAccount, targetName) {
      const message = findMessage(Mail, account, name, id);
      if (!message) return '';
      const target = findBox(Mail, targetAccount, targetName);
      if (!target) return '';
      try { Mail.move(message, { to: target }); } catch (error) { return ''; }
      return 'true';
    }

    function addresses(list) {
      const out = [];
      try {
        const items = list();
        for (let i = 0; i < items.length; i++) {
          let address = '';
          try { address = String(items[i].address() || ''); } catch (error) { address = ''; }
          if (address) out.push(address);
        }
      } catch (error) {}
      return out.join(', ');
    }

    function senderOf(outgoing) {
      try { return String(outgoing.sender() || ''); } catch (error) { return ''; }
    }

    function outgoingJSON(outgoing, kind) {
      if (!outgoing) return '';
      let body = '';
      try { body = String(outgoing.content() || ''); } catch (error) { body = ''; }
      return JSON.stringify({
        id: String(outgoing.id()),
        subject: String(outgoing.subject() || ''),
        body: body,
        to: addresses(outgoing.toRecipients),
        cc: addresses(outgoing.ccRecipients),
        bcc: addresses(outgoing.bccRecipients),
        kind: kind || 'compose',
        sender: senderOf(outgoing)
      });
    }
    """#

    public static func writePayload(
        subject: String,
        body: String,
        to: String = "",
        cc: String = "",
        bcc: String = "",
        kind: String = "compose",
        sender: String = ""
    ) -> String {
        let payload: [String: String] = [
            "subject": subject,
            "body": body,
            "to": to,
            "cc": cc,
            "bcc": bcc,
            "kind": kind,
            "sender": sender
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }
}

/// Почему osascript не отдал ответ. Причина показывается владельцу.
public enum MailScriptFailure: Equatable, Sendable {
    /// Mail.app не запущен (osascript: procNotFound / -600).
    case notRunning
    /// TCC запретил Avedo управлять «Почтой» (-1743).
    case automationDenied
    /// TCC ещё не выдал разрешение и требует подтверждения (-1744).
    case consentRequired
    /// osascript не ответил за отведённое время.
    case timedOut
    /// Прочий сбой: текст stderr.
    case failed(String)

    public var issue: MailIssue {
        switch self {
        case .notRunning: .notRunning
        case .automationDenied: .automationDenied
        case .consentRequired: .consentRequired
        case .timedOut: .timedOut
        case .failed(let text): .failed(text)
        }
    }

    public init(issue: MailIssue) {
        switch issue {
        case .notRunning: self = .notRunning
        case .automationDenied: self = .automationDenied
        case .consentRequired: self = .consentRequired
        case .timedOut: self = .timedOut
        case .noAccounts: self = .failed(issue.message)
        case .failed(let text): self = .failed(text)
        }
    }

    /// Разбирает stderr osascript. Коды TCC и «Почта не запущена» приходят текстом.
    /// `nil` — признаков сбоя нет.
    public static func classify(stderr: String, timedOut: Bool = false) -> MailScriptFailure? {
        if timedOut { return .timedOut }
        let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let text = trimmed.lowercased()
        if text.contains("-1743") || text.contains("erraeveventnotpermitted") || text.contains("not authorized to send apple events") {
            return .automationDenied
        }
        if text.contains("-1744") || text.contains("erraeveventwouldrequireuserconsent") {
            return .consentRequired
        }
        if text.contains("-600") || text.contains("procnotfound") || text.contains("isn't running") || text.contains("isn’t running") || text.contains("не запущен") {
            return .notRunning
        }
        let firstLine = trimmed
            .split(whereSeparator: { $0.isNewline })
            .first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? trimmed
        return .failed(String(firstLine.prefix(300)))
    }
}

/// Ответ одного запуска osascript: текст, причина сбоя, stderr и код выхода.
public struct MailScriptReport: Equatable, Sendable {
    public var text: String?
    public var failure: MailScriptFailure?
    public var stderr: String
    public var exitCode: Int32

    public init(text: String? = nil, failure: MailScriptFailure? = nil, stderr: String = "", exitCode: Int32 = 0) {
        self.text = text
        self.failure = failure
        self.stderr = stderr
        self.exitCode = exitCode
    }

    public static func success(_ text: String) -> MailScriptReport {
        MailScriptReport(text: text)
    }

    public static func fail(_ failure: MailScriptFailure, stderr: String = "", exitCode: Int32 = -1) -> MailScriptReport {
        MailScriptReport(failure: failure, stderr: stderr, exitCode: exitCode)
    }

    public var isSuccess: Bool { failure == nil }

    public var issue: MailIssue? { failure?.issue }

    /// Текст без пробелов по краям; пустая строка превращается в nil.
    public var trimmedText: String? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

public protocol MailScriptRunning: Sendable {
    func run(operation: String, arguments: [String], input: String, timeout: TimeInterval) -> MailScriptReport
}

public struct MailScriptRunner: MailScriptRunning {
    public init() {}

    public func run(
        operation: String,
        arguments: [String] = [],
        input: String = "",
        timeout: TimeInterval = 60
    ) -> MailScriptReport {
        let url: URL
        do {
            url = try Self.scriptFile()
        } catch {
            return .fail(.failed("не удалось записать скрипт почты"))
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
        let output = DataBox()
        let errors = DataBox()
        let exited = DispatchSemaphore(value: 0)
        let outputDone = DispatchSemaphore(value: 0)
        let errorDone = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do {
            try process.run()
        } catch {
            return .fail(.failed("не удалось запустить osascript: \(error.localizedDescription)"))
        }
        DispatchQueue.global(qos: .userInitiated).async {
            output.data = outputPipe.fileHandleForReading.readDataToEndOfFile()
            outputDone.signal()
        }
        DispatchQueue.global(qos: .utility).async {
            errors.data = errorPipe.fileHandleForReading.readDataToEndOfFile()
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
        let stderr = { () -> String in
            _ = errorDone.wait(timeout: .now() + 0.5)
            return String(data: errors.data, encoding: .utf8) ?? ""
        }()
        if outputDone.wait(timeout: .now() + 2) == .timedOut {
            return .fail(.timedOut, stderr: stderr)
        }
        let text = String(data: output.data, encoding: .utf8) ?? ""
        if timedOut {
            return .fail(.timedOut, stderr: stderr)
        }
        let exitCode = process.terminationStatus
        if exitCode != 0 {
            let failure = MailScriptFailure.classify(stderr: stderr)
                ?? .failed("osascript завершился с кодом \(exitCode)")
            return .fail(failure, stderr: stderr, exitCode: exitCode)
        }
        return .success(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func scriptFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("desk-mail.js")
        let data = Data(MailScript.source.utf8)
        let existing = try? Data(contentsOf: url)
        if existing != data {
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
        return url
    }
}

public actor MailScriptQueue {
    private let runner: any MailScriptRunning
    private var tail: Task<MailScriptReport, Never>?

    public init(runner: any MailScriptRunning = MailScriptRunner()) {
        self.runner = runner
    }

    public func run(
        operation: String,
        arguments: [String] = [],
        input: String = "",
        timeout: TimeInterval = 60
    ) async -> MailScriptReport {
        let previous = tail
        let runner = self.runner
        let task = Task.detached(priority: .userInitiated) { () -> MailScriptReport in
            _ = await previous?.value
            return runner.run(operation: operation, arguments: arguments, input: input, timeout: timeout)
        }
        tail = task
        return await task.value
    }
}

private final class DataBox: @unchecked Sendable {
    var data = Data()
}
