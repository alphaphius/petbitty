import AppKit
import ImageIO
import UniformTypeIdentifiers

@main struct AssembleCartoon {
    static func main() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        precondition(args.count == 6, "Usage: assembler source.png output-directory name1 name2 name3 name4")
        let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[0]) as CFURL, nil)!
        let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        let aligned = AtlasAlignment(image: sheet, columns: 4, rows: 4, usedRows: 4)
        let folder = URL(fileURLWithPath: args[1], isDirectory: true)
        let size = 240
        for (row, name) in args.dropFirst(2).enumerated() {
            let id = "cartoon-" + name.lowercased().replacingOccurrences(of: " ", with: "-")
            let bitmap = CGContext(data: nil, width: size*2, height: size*3, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            var distinct = Set<Data>()
            for col in 0..<4 {
                guard let image = aligned.frame(sheet: sheet, row: row, column: col, columns: 4),
                      let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                      let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]),
                      distinct.insert(png).inserted else {
                    throw NSError(domain: "Unusable or duplicate pose: \(name), column \(col + 1)", code: 1)
                }
                let index = [0,1,2,4][col]
                bitmap.draw(cg, in: CGRect(x: (index%2)*size,y: (2-index/2)*size,width: size,height: size))
                if col >= 2 {
                    bitmap.draw(cg, in: CGRect(x: size,y: (2-index/2)*size,width: size,height: size))
                }
            }
            let file = id + ".png"
            let png = CGImageDestinationCreateWithURL(folder.appendingPathComponent(file) as CFURL,
                UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(png, bitmap.makeImage()!, nil)
            precondition(CGImageDestinationFinalize(png))
            let manifest: [String: Any] = [
                "id":id, "name":name, "image":file, "columns":2, "rows":3, "fps":8,
                "fixedGrid":true, "actions":["walk":0,"idle":1,"sleep":2],
                "clips":[
                    "walk":["row":0,"frames":[0,1],"durations":[0.15,0.15],"loop":true],
                    "idle":["row":1,"frames":[0],"durations":[1.0],"loop":true],
                    "sleep":["row":2,"frames":[0],"durations":[1.0],"loop":true]
                ]
            ]
            try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys,.prettyPrinted])
                .write(to: folder.appendingPathComponent(id + ".json"), options:.atomic)
        }
    }
}
