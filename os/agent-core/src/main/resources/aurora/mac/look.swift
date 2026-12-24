// Looks at one picture with macOS's built-in Vision framework: offline, nothing to download.
// Reads image bytes from standard input and prints {"labels":[...],"text":[...],"people":n}.
import Foundation
import Vision

let data = FileHandle.standardInput.readDataToEndOfFile()
let labels = VNClassifyImageRequest()
let text = VNRecognizeTextRequest()
text.recognitionLevel = .accurate
text.automaticallyDetectsLanguage = true
let people = VNDetectHumanRectanglesRequest()
let faces = VNDetectFaceRectanglesRequest() // counts faces only; it does not recognise anyone
do { try VNImageRequestHandler(data: data).perform([labels, text, people, faces]) }
catch { FileHandle.standardError.write(Data("\(error)\n".utf8)); exit(1) }

let seen = (labels.results ?? []).filter { $0.confidence > 0.25 }.prefix(8)
    .map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
let read = (text.results ?? []).compactMap { $0.topCandidates(1).first }.filter { $0.confidence >= 0.3 }.map { $0.string }
let out: [String: Any] = ["labels": Array(seen), "text": read, "people": max(people.results?.count ?? 0, faces.results?.count ?? 0)]
print(String(data: try! JSONSerialization.data(withJSONObject: out), encoding: .utf8)!)
