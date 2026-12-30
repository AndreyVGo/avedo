import Testing
@testable import AvedoCore

struct EmbeddingSettingsTests {
    @Test func protocolShowsTwoServicesAndReadsLegacyProvidersAsOpenAICompatible() {
        #expect(EmbeddingProtocol.allCases == [.openAICompatible, .voyage])
        #expect(EmbeddingProtocol.openAICompatible.title == deskLocalized("OpenAI-совместимый API"))
        #expect(EmbeddingProtocol.voyage.title == deskLocalized("Voyage AI (Anthropic)"))
        #expect(EmbeddingProtocol(provider: .ollama) == .openAICompatible)
        #expect(EmbeddingProtocol(provider: .lmStudio) == .openAICompatible)
        #expect(EmbeddingProtocol(provider: .openAI) == .openAICompatible)
        #expect(EmbeddingProtocol(provider: .api) == .openAICompatible)
        #expect(EmbeddingProtocol(provider: .voyage) == .voyage)
        #expect(EmbeddingProtocol.openAICompatible.provider == .api)
        #expect(EmbeddingProtocol.voyage.provider == .voyage)
    }

    @Test func keyIsRequiredOnlyForVoyageAndHostedOpenAI() {
        #expect(EmbeddingProtocol.voyage.requiresKey(baseURL: "http://127.0.0.1:11434/v1"))
        #expect(EmbeddingProtocol.openAICompatible.requiresKey(baseURL: "https://api.openai.com/v1"))
        #expect(EmbeddingProtocol.openAICompatible.requiresKey(baseURL: "HTTPS://API.OPENAI.COM/v1"))
        #expect(EmbeddingProtocol.openAICompatible.requiresKey(baseURL: "https://api.openai.com.evil.example/v1") == false)
        #expect(EmbeddingProtocol.openAICompatible.requiresKey(baseURL: "http://127.0.0.1:11434/v1") == false)
        #expect(EmbeddingProtocol.openAICompatible.requiresKey(baseURL: "http://127.0.0.1:1234/v1") == false)
        #expect(EmbeddingProtocol.openAICompatible.requiresKey(baseURL: "https://proxy.example.com/v1") == false)
        #expect(EmbeddingProtocol.openAICompatible.requiresKey(baseURL: "") == false)
        #expect(EmbeddingProtocol.host(of: "http://127.0.0.1:11434/v1") == "127.0.0.1")
        #expect(EmbeddingProtocol.host(of: "") == nil)
    }

    @Test func presetsFillOnlyAddressAndModel() {
        #expect(EmbeddingServicePreset.manual.baseURL.isEmpty)
        #expect(EmbeddingServicePreset.manual.model.isEmpty)
        #expect(EmbeddingServicePreset.ollama.baseURL == "http://127.0.0.1:11434/v1")
        #expect(EmbeddingServicePreset.ollama.model == "bge-m3")
        #expect(EmbeddingServicePreset.lmStudio.baseURL == "http://127.0.0.1:1234/v1")
        #expect(EmbeddingServicePreset.lmStudio.model == "text-embedding-nomic-embed-text-v1.5")
        #expect(EmbeddingServicePreset.openAI.baseURL == "https://api.openai.com/v1")
        #expect(EmbeddingServicePreset.openAI.model == "text-embedding-3-small")
        #expect(EmbeddingServicePreset.matching(baseURL: " http://127.0.0.1:11434/v1/ ", model: " bge-m3 ") == .ollama)
        #expect(EmbeddingServicePreset.matching(baseURL: "http://127.0.0.1:11434", model: "bge-m3") == nil)
        #expect(EmbeddingServicePreset.matching(baseURL: "https://api.openai.com/v1", model: "text-embedding-3-large") == nil)
        #expect(EmbeddingServicePreset.matching(baseURL: "", model: "") == nil)
    }

    @Test func presetKeepsLegacyOpenAICompatibleProvidersAndDropsOldProtocols() {
        #expect(EmbeddingServicePreset.ollama.provider(startingFrom: .ollama) == .api)
        #expect(EmbeddingServicePreset.openAI.provider(startingFrom: .ollama) == .api)
        #expect(EmbeddingServicePreset.ollama.provider(startingFrom: .voyage) == .api)
        #expect(EmbeddingServicePreset.lmStudio.provider(startingFrom: .api) == .api)
        #expect(EmbeddingServicePreset.openAI.provider(startingFrom: .openAI) == .openAI)
        #expect(EmbeddingServicePreset.ollama.provider(startingFrom: .lmStudio) == .lmStudio)
    }

    @Test func draftChecksAddressLikeTheClientEndpoint() {
        #expect(EmbeddingDraft(baseURL: "").addressProblem == .missing)
        #expect(EmbeddingDraft(baseURL: "   ").addressProblem == .missing)
        #expect(EmbeddingDraft(baseURL: "http://").addressProblem == .invalid)
        #expect(EmbeddingDraft(baseURL: "api.openai.com/v1").addressProblem == .invalid)
        #expect(EmbeddingDraft(baseURL: "ftp://example.com/v1").addressProblem == .invalid)
        #expect(EmbeddingDraft(baseURL: "http:///v1").addressProblem == .invalid)
        #expect(EmbeddingDraft(baseURL: "https://api.openai.com/v1").addressProblem == nil)
        #expect(EmbeddingDraft(baseURL: "http://127.0.0.1:11434/v1").addressProblem == nil)
        #expect(EmbeddingDraft(baseURL: "http://").addressError != nil)
        #expect(EmbeddingDraft(baseURL: "").addressError == nil)
        #expect(EmbeddingDraft(baseURL: "https://api.openai.com/v1").addressError == nil)
    }

    @Test func draftIsSavableOnlyWithCompleteValidConfiguration() {
        let voyage = EmbeddingDraft(
            provider: .voyage,
            baseURL: "https://api.voyageai.com/v1",
            model: "voyage-4-lite"
        )
        #expect(voyage.keyIsRequired)
        #expect(voyage.keyError == deskLocalized("Для выбранного провайдера нужен ключ API."))
        #expect(voyage.isSavable == false)

        var withKey = voyage
        withKey.apiKey = "  vk-test  "
        #expect(withKey.keyError == nil)
        #expect(withKey.isSavable)
        #expect(withKey.choice == EmbeddingChoice(provider: .voyage, name: "voyage-4-lite", baseURL: "https://api.voyageai.com/v1"))

        let local = EmbeddingDraft(
            provider: .api,
            baseURL: "http://127.0.0.1:1234/v1",
            model: "text-embedding-nomic-embed-text-v1.5"
        )
        #expect(local.keyIsRequired == false)
        #expect(local.isSavable)

        let hostedOpenAI = EmbeddingDraft(
            provider: .api,
            baseURL: "https://api.openai.com/v1",
            model: "text-embedding-3-small"
        )
        #expect(hostedOpenAI.keyIsRequired)
        #expect(hostedOpenAI.isSavable == false)

        var incomplete = local
        incomplete.model = "   "
        #expect(incomplete.isSavable == false)

        var partialAddress = local
        partialAddress.baseURL = "http://"
        #expect(partialAddress.isSavable == false)
    }

    @Test func draftIsSavedOnlyWhenValidAndDifferent() {
        let saved = EmbeddingChoice(provider: .ollama, name: "bge-m3", baseURL: "http://127.0.0.1:11434")
        var draft = EmbeddingDraft(choice: saved)
        #expect(draft.needsSave(comparedTo: saved, storedKey: "") == false)
        #expect(draft.needsSave(comparedTo: saved, storedKey: "  ") == false)

        draft.apiKey = " local-key "
        #expect(draft.needsSave(comparedTo: saved, storedKey: "") == true)
        #expect(draft.needsSave(comparedTo: saved, storedKey: "local-key") == false)

        draft = EmbeddingDraft(provider: .api, baseURL: "http://127.0.0.1:11434/v1", model: "bge-m3")
        #expect(draft.needsSave(comparedTo: saved, storedKey: "") == true)

        draft.baseURL = "http://127.0.0.1:11434/v1/"
        var trimmedSaved = saved
        trimmedSaved.provider = .api
        trimmedSaved.baseURL = " http://127.0.0.1:11434/v1/ "
        #expect(draft.needsSave(comparedTo: trimmedSaved, storedKey: "") == false)

        draft.baseURL = "http://"
        #expect(draft.needsSave(comparedTo: saved, storedKey: "") == false)

        draft = EmbeddingDraft(provider: .voyage, baseURL: "https://api.voyageai.com/v1", model: "voyage-4-lite")
        #expect(draft.needsSave(comparedTo: saved, storedKey: "") == false)
        draft.apiKey = "vk"
        #expect(draft.needsSave(comparedTo: saved, storedKey: "") == true)
    }

    @Test func draftReadsSavedChoiceWithoutItsKey() {
        let choice = EmbeddingChoice(provider: .openAI, name: "text-embedding-3-small", baseURL: "https://api.openai.com/v1")
        let draft = EmbeddingDraft(choice: choice)
        #expect(draft.provider == .openAI)
        #expect(draft.service == .openAICompatible)
        #expect(draft.baseURL == choice.baseURL)
        #expect(draft.model == choice.name)
        #expect(draft.apiKey.isEmpty)
        #expect(draft.isSavable == false)
    }
}
