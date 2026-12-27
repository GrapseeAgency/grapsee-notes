import XCTest
@testable import NotesCore

final class AdvancedImageProfileMetadataTests:XCTestCase{
    private let profile=Data(base64Encoded:"AAACTGxjbXMEQAAAbW50clJHQiBYWVogB+oADAAbAAsAGwAfYWNzcEFQUEwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAPbWAAEAAAAA0y1sY21zAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAALZGVzYwAAAQgAAAA2Y3BydAAAAUAAAABMd3RwdAAAAYwAAAAUY2hhZAAAAaAAAAAsclhZWgAAAcwAAAAUYlhZWgAAAeAAAAAUZ1hZWgAAAfQAAAAUclRSQwAAAggAAAAgZ1RSQwAAAggAAAAgYlRSQwAAAggAAAAgY2hybQAAAigAAAAkbWx1YwAAAAAAAAABAAAADGVuVVMAAAAaAAAAHABzAFIARwBCACAAYgB1AGkAbAB0AC0AaQBuAABtbHVjAAAAAAAAAAEAAAAMZW5VUwAAADAAAAAcAE4AbwAgAGMAbwBwAHkAcgBpAGcAaAB0ACwAIAB1AHMAZQAgAGYAcgBlAGUAbAB5WFlaIAAAAAAAAPbWAAEAAAAA0y1zZjMyAAAAAAABDEIAAAXe///zJQAAB5MAAP2Q///7of///aIAAAPcAADAblhZWiAAAAAAAABvoAAAOPUAAAOQWFlaIAAAAAAAACSfAAAPhAAAtsNYWVogAAAAAAAAYpcAALeHAAAY2XBhcmEAAAAAAAMAAAACZmYAAPKnAAANWQAAE9AAAApbY2hybQAAAAAAAwAAAACj1wAAVHsAAEzNAACZmgAAJmYAAA9c")!
    private let png=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAACAAAAAYCAIAAAAUMWhjAAAALElEQVR4nO3NsQkAAAgEsRN+AQv3X9UltDtInwKa/AkTeGRgYGBgYGBgcGMB/OEQTJy98TAAAAAASUVORK5CYII=")!
    private let jpeg=Data(base64Encoded:"/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAMCAgICAgMCAgIDAwMDBAYEBAQEBAgGBgUGCQgKCgkICQkKDA8MCgsOCwkJDRENDg8QEBEQCgwSExIQEw8QEBD/2wBDAQMDAwQDBAgEBAgQCwkLEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBD/wAARCAAYACADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD5V8G/Av8A1f8Aofp/DXu3g34Ff6v/AEP0/hqTwb+0P8Hfk/4o7xl2/wCXG1/+SK928G/tD/B393/xR3jLt/y42v8A8kV+a4upxD/0DT/D/M+j8HOKOKv3f+yz6dv8z4v8G/Ar/V/6H6fw164/wK/4o3W/9D/5hl1/D/0yat7wb+0P8Hf3f/FHeMu3/Lja/wDyRXrr/tD/AAd/4Q3W/wDijvGX/IMuv+XG1/55N/08V+qupxD7eH+zT3Xbv6nD4c8UcVf2VV/2Wf8ADn2/lfmeMeDPgV/q/wDQ/T+Gvd/BvwL/ANX/AKH6fw0UV+X4vOMX/Mflvg5xZmn7v952PKfBnwK/1f8Aofp/DXrj/Av/AIo3Wv8AQ/8AmGXP8P8A0yaiiv1b+2MX7eHvdV+Zw+HPFmaf2VV/ef8ALuf/AKSz/9k=")!
    func testPngIccEmbedRemoveAndIdempotence()throws{
        let embedded=try AdvancedImageProfileMetadata.png(png,profile:profile)
        XCTAssertNotEqual(embedded,png)
        XCTAssertNotNil(embedded.range(of:Data("iCCP".utf8)))
        XCTAssertEqual(try AdvancedImageProfileMetadata.png(embedded,profile:profile),embedded)
        XCTAssertEqual(try AdvancedImageProfileMetadata.png(embedded,profile:nil),png)
    }
    func testJpegIccEmbedRemoveAndIdempotence()throws{
        let embedded=try AdvancedImageProfileMetadata.jpeg(jpeg,profile:profile)
        XCTAssertNotEqual(embedded,jpeg)
        XCTAssertNotNil(embedded.range(of:Data("ICC_PROFILE".utf8)))
        XCTAssertEqual(try AdvancedImageProfileMetadata.jpeg(embedded,profile:profile),embedded)
        XCTAssertEqual(try AdvancedImageProfileMetadata.jpeg(embedded,profile:nil),jpeg)
    }
    func testRejectMalformedProfilesAndImages()throws{
        XCTAssertThrowsError(try AdvancedImageProfileMetadata.png(png,profile:Data(repeating:0,count:128)))
        XCTAssertThrowsError(try AdvancedImageProfileMetadata.jpeg(Data([0xff,0xd8,0xff,0xd9]),profile:profile))
        XCTAssertThrowsError(try AdvancedImageProfileMetadata.png(Data(png.dropLast()),profile:profile))
    }
}
