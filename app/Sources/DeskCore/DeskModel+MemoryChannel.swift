import Foundation

extension DeskModel {
    public func refreshMemory() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = Self.normalizedQuery(text)
        let choice = embeddingChoice
        if lastSearchQuery == normalized, lastSearchEmbedding == choice {
            return
        }
        lastSearchQuery = normalized
        lastSearchEmbedding = choice
        memoryTask?.cancel()
        memoryTask = nil
        memoryGeneration += 1
        let generation = memoryGeneration
        if text.isEmpty {
            memoryHits = []
            clearMemorySearchStatus()
        } else if let memory {
            memoryTask = Task { [weak self] in
                let outcome: Result<[MemoryHit], Error>
                do {
                    outcome = .success(try await memory.searchAsync(query: text, embedding: choice))
                } catch {
                    outcome = .failure(error)
                }
                await MainActor.run {
                    guard let self, self.memoryGeneration == generation else { return }
                    switch outcome {
                    case .success(let hits):
                        self.memoryHits = hits
                        self.clearMemorySearchStatus()
                    case .failure(let error):
                        self.memoryHits = []
                        self.memoryStatus = "\(MemoryCopy.failed) \(error.localizedDescription)"
                    }
                }
            }
        } else {
            memoryHits = []
            memoryStatus = MemoryCopy.missing
        }
        refreshChannel()
    }

    private func refreshChannel() {
        channelTask?.cancel()
        channelTask = nil
        channelGeneration += 1
        let generation = channelGeneration
        channelText = nil
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            channelHits = []
            channelStatus = nil
            return
        }
        guard let channel else {
            channelHits = []
            channelStatus = ChannelCopy.missing
            return
        }
        let choice = embeddingChoice
        channelTask = Task { [weak self] in
            let outcome: Result<[ChannelHit], Error>
            do {
                outcome = .success(try await channel.search(query: text, embedding: choice))
            } catch {
                outcome = .failure(error)
            }
            await MainActor.run {
                guard let self, self.channelGeneration == generation else { return }
                switch outcome {
                case .success(let hits):
                    self.channelHits = ChannelHit.limited(hits)
                    self.channelStatus = nil
                case .failure(let error):
                    self.channelHits = []
                    self.channelStatus = "\(ChannelCopy.failed) \(error.localizedDescription)"
                }
            }
        }
    }

    public func openChannel(_ id: String) {
        let card = place.cardID
        let section = place.section
        guard let channel, channelHits.contains(where: { $0.id == id }) else { return }
        Task {
            do {
                let text = try await channel.read(identifier: id)
                await MainActor.run {
                    self.channelText = text
                    self.place.cardID = card
                    self.place.section = section
                }
            } catch {
                await MainActor.run {
                    self.channelStatus = "\(ChannelCopy.failed) \(error.localizedDescription)"
                    self.place.cardID = card
                    self.place.section = section
                }
            }
        }
    }

    public func openMemory(_ id: String) {
        let card = place.cardID
        let section = place.section
        defer {
            place.cardID = card
            place.section = section
        }
        guard let memory else {
            memoryStatus = MemoryCopy.missing
            return
        }
        do {
            memoryText = try memory.read(identifier: id)
        } catch {
            memoryStatus = "\(MemoryCopy.failed) \(error.localizedDescription)"
        }
    }

    public func remember() {
        guard let draft = memoryDraft() else {
            memoryStatus = MemoryCopy.nothing
            return
        }
        guard let memory else {
            memoryStatus = MemoryCopy.missing
            return
        }
        do {
            _ = try memory.remember(draft)
            memoryStatus = MemoryCopy.saved
        } catch {
            memoryStatus = "\(MemoryCopy.failed) \(error.localizedDescription)"
        }
    }

    func memoryDraft() -> MemoryDraft? {
        if let package = placePackage() {
            var lines = ["Место: \(package.place)"]
            if let id = package.id, !id.isEmpty {
                lines.append("Идентификатор: \(id)")
            }
            if let status = package.status, !status.isEmpty {
                lines.append("Статус: \(status)")
            }
            if !package.onScreen.isEmpty {
                lines.append("На экране: \(package.onScreen.joined(separator: ", "))")
            }
            if package.place == "analytics",
               hoursLine.value == Money.notCalculated
                || costLine.value == Money.notCalculated
                || marginLine.value == Money.notCalculated
            {
                lines.append("Сумма: \(Money.notCalculated)")
            }
            let title: String
            if let packageTitle = package.title, !packageTitle.isEmpty {
                title = packageTitle
            } else if package.place == "analytics" {
                title = "Аналитика"
            } else {
                title = "Место"
            }
            let slug = package.id ?? (package.place == "analytics" ? "analytics" : "mesto")
            return MemoryDraft(title: title, slug: slug, body: lines.joined(separator: "\n"))
        }
        return nil
    }

    private func clearMemorySearchStatus() {
        if memoryStatus == MemoryCopy.missing || memoryStatus?.hasPrefix(MemoryCopy.failed) == true {
            memoryStatus = nil
        }
    }
}
