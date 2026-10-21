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
}
