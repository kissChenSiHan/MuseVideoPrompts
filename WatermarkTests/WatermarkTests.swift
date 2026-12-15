import XCTest
@testable import WatermarkTool

final class WatermarkTests: XCTestCase {
func testExtractLinkFromShareText() {
let text = "6.61 复制打开抖音，看看 https://v.douyin.com/B8XFN9DzHtA/ ytr:/"
XCTAssertEqual(DouyinParser.extractLink(from: text), "https://v.douyin.com/B8XFN9DzHtA/")
}

func testWorkIDAndType() {
let note = DouyinParser.workIDAndType(from: "https://www.iesdouyin.com/share/note/7718718319004883065/")
XCTAssertEqual(note?.id, "7718718319004883065")
XCTAssertEqual(note?.isVideo, false)
let video = DouyinParser.workIDAndType(from: "https://www.douyin.com/video/7300000000000000000")
XCTAssertEqual(video?.isVideo, true)
}

func testExtractRouterData() {
let html = "<script>window._ROUTER_DATA = {\"a\":{\"b\":\"}not end\"},\"c\":1}</script>"
let data = DouyinParser.extractRouterData(from: html) as? [String: Any]
XCTAssertEqual(data?["c"] as? Int, 1)
}
}
