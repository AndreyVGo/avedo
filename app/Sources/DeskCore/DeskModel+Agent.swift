import Foundation

extension DeskModel {
    public func placePackage() -> PlacePackage? {
        if place.section == .analytics {
            let hoursEmpty = Money.parse(hours) == nil
            let rateEmpty = Money.parse(clientRate) == nil
            let sumCalculated = costLine.value != Money.notCalculated
            return PlacePackage(
                place: "analytics",
                onScreen: [
                    hoursEmpty ? "часы пустые" : "часы вписаны",
                    rateEmpty ? "ставка пустая" : "ставка вписана",
                    sumCalculated ? "сумма рассчитана" : "сумма не рассчитана",
                ],
                allowed: AgentCopy.analyticsAllowed
            )
        }
        switch selection {
        case .card(let id):
            guard let card = card(id) else { return nil }
            var screen = [card.column.title, quadrantTitle(card.quadrant)]
            if let who = card.who, !who.isEmpty {
                screen.append(who)
            }
            let status = card.column == .back ? "ждут вас" : card.column.title
            return PlacePackage(
                place: "task",
                id: card.id,
                title: card.title,
                status: status,
                onScreen: screen,
                allowed: AgentCopy.taskAllowed
            )
        case .decision(let id):
            guard let decision = decision(id) else { return nil }
            let answered = answers[id] != nil
            var screen = [decision.kind]
            if answered {
                screen.append("что уже решено")
            } else if decision.blocked {
                screen.append("нет денег у провайдера")
            } else {
                screen.append("нужен ваш выбор")
            }
            return PlacePackage(
                place: "task",
                id: decision.id,
                title: decision.title,
                status: answered ? "решено" : "ждут вас",
                onScreen: screen,
                allowed: AgentCopy.taskAllowed
            )
        case .node, .none:
            return nil
        }
    }

    public func askAgent() {
        guard agentSession?.isRunning != true else { return }
        guard placePackage() != nil else {
            agentChoice = false
            agentNote = AgentCopy.placeMissing
            return
        }
        guard !commands.isEmpty else {
            agentChoice = false
            agentNote = AgentCopy.commandMissing
            return
        }
        agentNote = nil
        choiceTaken = false
        agentChoice = true
    }

    public func setAgentChoice(_ shown: Bool) {
        if agentChoice && !shown && !choiceTaken && agentSession?.isRunning != true {
            agentNote = AgentCopy.commandMissing
        }
        if !shown {
            choiceTaken = false
        }
        agentChoice = shown
    }

    public func beginAgent(_ commandID: String) {
        choiceTaken = true
        agentChoice = false
        guard agentSession?.isRunning != true else { return }
        guard let package = placePackage() else {
            agentNote = AgentCopy.placeMissing
            return
        }
        guard let command = commands.first(where: { $0.id == commandID }) else {
            agentNote = AgentCopy.commandMissing
            return
        }
        let arguments = AgentLaunch.sessionArguments(for: command)
        switch runner.open(
            executable: command.executable,
            arguments: arguments,
            workingDirectory: store?.agentWorkingDirectory,
            firstInput: package.json,
            onOutput: { [weak self] text in
                self?.agentOutput = text
            },
            onFinish: { [weak self] in
                self?.agentRunning = false
            }
        ) {
        case .running(let session):
            agentSession = session
            agentOutput = session.output
            agentRunning = true
            agentNote = nil
        case .failed(let message):
            agentSession = nil
            agentRunning = false
            agentNote = message
        }
    }

    public func sendToAgent(_ text: String) {
        agentSession?.send(text)
    }

    public func stopAgent() {
        agentSession?.terminate()
        agentSession = nil
        agentRunning = false
    }

    public func setCommandArguments(_ text: String) {
        guard let index = commands.firstIndex(where: { $0.id == editingCommandID }) else { return }
        let lines = text.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty }
        guard commands[index].arguments != lines else { return }
        var next = commands
        next[index].arguments = lines
        commands = next
    }
}
