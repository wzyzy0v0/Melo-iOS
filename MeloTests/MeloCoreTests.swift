import XCTest
@testable import Melo

final class MeloCoreTests: XCTestCase {
    func testLRCWithTranslation() {
        let lrc = """
        [00:12.50]Hello world
        [00:18.00]Second line
        """
        let tlyric = """
        [00:12.50]你好世界
        [00:18.02]第二行
        """
        let parsed = MeloLyricsParser.parseLRC(lrc, translation: tlyric, source: "Test")
        XCTAssertEqual(parsed.lines.count, 2)
        XCTAssertEqual(parsed.lines[0].text, "Hello world")
        XCTAssertEqual(parsed.lines[0].translation, "你好世界")
        XCTAssertEqual(parsed.lines[1].translation, "第二行")

        let shifted = parsed.toPlayerLyrics(offsetSeconds: 1.5)
        XCTAssertEqual(shifted.lines[0].time, 14.0, accuracy: 0.01)
    }

    func testYRCWordTiming() {
        let yrc = "[1000,2500](1000,500,0)你(1500,500,0)好(2000,1500,0)Melo"
        let parsed = MeloLyricsParser.parseYRC(yrc)
        XCTAssertTrue(parsed.hasWordTiming)
        XCTAssertEqual(parsed.lines.count, 1)
        XCTAssertEqual(parsed.lines[0].text, "你好Melo")
        XCTAssertEqual(parsed.lines[0].words.count, 3)
        XCTAssertEqual(parsed.lines[0].time, 1.0, accuracy: 0.001)
    }

    func testDesktopBackupRoundTrip() throws {
        let sampleDesktopJSON = """
        {
          "app": "Melo",
          "schemaVersion": 1,
          "exportedAt": "2026-12-25T12:00:00Z",
          "data": {
            "localPlaylists": [
              {
                "id": "pl-1",
                "name": "夜晚单曲",
                "tracks": [
                  { "id": "local:demo.flac", "source": "local", "title": "夜航", "artist": "Melo", "album": "Test", "durationMs": 180000 }
                ]
              }
            ],
            "likedTrackIds": ["local:demo.flac", "ncm:12345"],
            "trackLyricOffsets": { "local:demo.flac": -0.5 },
            "transitionMode": "crossfade",
            "crossfadeSeconds": 5.5,
            "loudnessNormalization": true,
            "unknownFutureField": "ignored"
          }
        }
        """.data(using: .utf8)!

        let decoded = try MeloBackupService.decode(sampleDesktopJSON)
        XCTAssertEqual(decoded.localPlaylists?.count, 1)
        XCTAssertEqual(decoded.likedTrackIds?.count, 2)
        XCTAssertEqual(decoded.trackLyricOffsets?["local:demo.flac"], -0.5)
        XCTAssertEqual(decoded.crossfadeSeconds, 5.5)

        let reencoded = try MeloBackupService.encode(decoded)
        let roundTripped = try MeloBackupService.decode(reencoded)
        XCTAssertEqual(roundTripped.localPlaylists?.first?.name, "夜晚单曲")
    }

    func testLXScriptHeaderAndFallbackOrder() {
        let script = """
        /**
         * @name 测试音源
         * @description 演示用 LX 音源脚本
         * @version 2.1.0
         * @author wzy
         * @homepage https://example.com
         */
        lx.on('request', () => Promise.resolve(''))
        """
        let header = LXScriptHeaderParser.parse(script)
        XCTAssertEqual(header.name, "测试音源")
        XCTAssertEqual(header.version, "2.1.0")
        XCTAssertEqual(header.author, "wzy")

        let chain = LXScriptHeaderParser.qualityCandidates(preferred: .hires, available: ["128k", "320k", "flac"])
        XCTAssertEqual(chain, ["flac", "320k", "128k"])
    }
}
