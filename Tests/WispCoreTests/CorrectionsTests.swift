import XCTest
@testable import WispCore
final class CorrectionsTests: XCTestCase {
    private let known: Set<String> = ["the", "cluster", "deploy", "to", "we", "on", "friday", "ship", "tests", "test", "hello", "talk", "soon", "push", "it", "today", "say"]
    private func learn(_ inserted: String, _ field: String) -> Replacement? {
        Corrections.learned(inserted: inserted, field: field, isWord: { known.contains($0.lowercased()) })
    }
    func testLearnsRetypedName() {
        let learned = learn("Deploy to the cubernetes cluster.", "Notes\nDeploy to the Kubernetes cluster. More text")
        XCTAssertEqual(learned?.spoken, "cubernetes")
        XCTAssertEqual(learned?.written, "Kubernetes")
        XCTAssertEqual(learned?.learned, true)
    }
    func testLearnsCaseOnlyChange() {
        XCTAssertEqual(learn("Push it to github today.", "Push it to GitHub today.")?.written, "GitHub")
    }
    func testIgnoresUnchangedSentence() {
        XCTAssertNil(learn("Deploy to the cubernetes cluster.", "Deploy to the cubernetes cluster."))
    }
    func testIgnoresPasteRunIntoTextAround() {
        let any: (String) -> Bool = { _ in false }
        XCTAssertNil(Corrections.learned(inserted: "How's it going today?", field: "That part is doneHow's it going today?", isWord: any))
        XCTAssertNil(Corrections.learned(inserted: "Cool, that works fine.", field: "Order 10Cool, that works fine.", isWord: any))
        XCTAssertNil(Corrections.learned(inserted: "Send it to the team", field: "Send it to the teamwork list", isWord: any))
    }
    func testIgnoresTwoChangedWords() {
        XCTAssertNil(learn("Deploy to the cubernetes cluster.", "Deploy to the Kubernetes klaster."))
    }
    func testIgnoresShortSentences() {
        XCTAssertNil(learn("Ship it.", "Ship It."))
    }
    func testIgnoresOrdinaryWordChange() {
        XCTAssertNil(learn("Ship the test today.", "Ship the tests today."))
    }
    func testIgnoresFirstLetterOnlyChange() {
        XCTAssertNil(learn("Say hello to the team.", "Say Hello to the team."))
    }
    func testIgnoresUnrelatedWord() {
        XCTAssertNil(learn("Deploy the cluster friday.", "Deploy the banana friday."))
    }
    let techWords: (String) -> Bool = { ["the","we","run","on","pods","list","all","push","to","today","it","check","in","with"].contains($0.lowercased()) }
    func testLearnsTwoHeardWordsRetypedAsOne() { XCTAssertEqual(Corrections.learned(inserted: "We run cube CTL on all pods.", field: "We run kubectl on all pods.", isWord: techWords)?.spoken, "cube CTL") }
    func testLearnedMergeKeepsWrittenWord() { XCTAssertEqual(Corrections.learned(inserted: "Push it to get hub today.", field: "Push it to GitHub today.", isWord: techWords)?.written, "GitHub") }
    func testDeletedWordIsNotAMerge() { XCTAssertNil(Corrections.learned(inserted: "Check in with the team today.", field: "Check in with team today.", isWord: { _ in false })) }
}
