import AppKit
import SwiftUI
import Combine
import CoreText

enum Part: String, CaseIterable, Codable, Identifiable {
    case morning, afternoon, evening
    var id: String { rawValue }
    var name: String { self == .morning ? "上午" : (self == .afternoon ? "下午" : "晚上") }
    var english: String { rawValue.uppercased() }
    var symbol: String { self == .morning ? "sun.horizon" : (self == .afternoon ? "sun.max" : "moon.stars") }
    var pigment: Color { self == .morning ? Color(red:0.64,green:0.39,blue:0.15) : (self == .afternoon ? Color(red:0.26,green:0.40,blue:0.30) : Color(red:0.27,green:0.36,blue:0.52)) }
    static func at(_ date: Date = Date()) -> Part {
        let h = Calendar.current.component(.hour, from: date)
        return h < 12 ? .morning : (h < 18 ? .afternoon : .evening)
    }
}

struct TaskLine: Codable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    var part: Part
    var finished: Date?
    var isDone: Bool { finished != nil }
}
struct Tally {
    let total: Int
    let done: Int
    var remaining: Int { total - done }
    var percent: Int { total == 0 ? 0 : Int((100.0 * Double(done) / Double(total)).rounded()) }
}
extension Array where Element == TaskLine {
    var tally: Tally { Tally(total: count, done: filter { $0.isDone }.count) }
}

final class Ledger: ObservableObject {
    @Published private(set) var days: [String:[TaskLine]] = [:]
    @Published private(set) var issue: String? = nil
    let file: URL
    let backup: URL
    private var locked = false
    init(_ folder: URL) {
        file = folder.appendingPathComponent("tasks.json")
        backup = folder.appendingPathComponent("tasks.previous.json")
        guard FileManager.default.fileExists(atPath: file.path) || FileManager.default.fileExists(atPath: backup.path) else { return }
        if let value = Self.read(file) { days = value }
        else if let value = Self.read(backup) { days = value; issue = "已读取上一份可用的本地备份。" }
        else { locked = true; issue = "本地清单无法读取。已保留原文件，未覆盖。" }
    }
    private static func read(_ url: URL) -> [String:[TaskLine]]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode([String:[TaskLine]].self, from: data)
    }
    static func key(_ date: Date) -> String {
        let p = Calendar.current.dateComponents([.year,.month,.day], from: date)
        return String(format:"%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }
    func tasks(_ date: Date) -> [TaskLine] { days[Self.key(date)] ?? [] }
    @discardableResult private func commit(_ list: [TaskLine], _ date: Date) -> Bool {
        guard !locked else { return false }
        var next = days
        let key = Self.key(date)
        if list.isEmpty { next.removeValue(forKey: key) }
        else { next[key] = list }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
            let encoded = try encoder.encode(next)
            if Self.read(file) != nil, let prior = try? Data(contentsOf: file) {
                try prior.write(to: backup, options: .atomic)
            }
            try encoded.write(to: file, options: .atomic)
            days = next
            issue = nil
            return true
        } catch {
            issue = "没能保存这次修改。原来的待办仍在，请稍后重试。"
            return false
        }
    }
    @discardableResult func save(title: String, part: Part, id: UUID?, date: Date) -> Bool {
        let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 140 else { return false }
        var list = tasks(date)
        if let id {
            guard let index = list.firstIndex(where: { $0.id == id }) else { return false }
            list[index].title = value
            list[index].part = part
        } else { list.append(TaskLine(title:value,part:part,finished:nil)) }
        return commit(list,date)
    }
    @discardableResult func toggle(_ id: UUID, _ date: Date) -> Bool {
        var list = tasks(date)
        guard let index = list.firstIndex(where: { $0.id == id }) else { return false }
        list[index].finished = list[index].isDone ? nil : Date()
        return commit(list,date)
    }
    @discardableResult func delete(_ id: UUID, _ date: Date) -> Bool {
        let list = tasks(date)
        let next = list.filter { $0.id != id }
        return list.count != next.count && commit(next,date)
    }
}

enum Side: String, CaseIterable {
    case left, right, top, bottom
    var vertical: Bool { self == .left || self == .right }
    var size: CGSize { vertical ? CGSize(width:33,height:121) : CGSize(width:204,height:33) }
}
enum Snap {
    static func closeEdge(_ f:CGRect, _ s:CGRect, tolerance:CGFloat=20) -> Side? {
        let pairs: [(Side,CGFloat)] = [(.left,abs(f.minX-s.minX)),(.right,abs(f.maxX-s.maxX)),(.top,abs(f.maxY-s.maxY)),(.bottom,abs(f.minY-s.minY))]
        let nearest = pairs.min { $0.1 < $1.1 }
        return nearest.flatMap { $0.1 <= tolerance ? $0.0 : nil }
    }
    static func bound(_ x:CGFloat,_ lo:CGFloat,_ hi:CGFloat) -> CGFloat { min(max(x,lo),max(lo,hi)) }
    static func fit(_ rect:CGRect, screen:CGRect, margin:CGFloat=9) -> CGRect {
        let w=min(rect.width,screen.width-2*margin), h=min(rect.height,screen.height-2*margin)
        return CGRect(x:bound(rect.minX,screen.minX+margin,screen.maxX-w-margin),y:bound(rect.minY,screen.minY+margin,screen.maxY-h-margin),width:w,height:h)
    }
    static func chip(_ edge:Side, _ middle:CGPoint, _ s:CGRect) -> CGRect {
        let z=edge.size, gap:CGFloat=2
        let rect=fit(CGRect(x:middle.x-z.width/2,y:middle.y-z.height/2,width:z.width,height:z.height),screen:s,margin:gap)
        switch edge {
        case .left: return CGRect(x:s.minX+gap,y:rect.minY,width:rect.width,height:rect.height)
        case .right: return CGRect(x:s.maxX-z.width-gap,y:rect.minY,width:rect.width,height:rect.height)
        case .top: return CGRect(x:rect.minX,y:s.maxY-z.height-gap,width:rect.width,height:rect.height)
        case .bottom: return CGRect(x:rect.minX,y:s.minY+gap,width:rect.width,height:rect.height)
        }
    }
    static func paper(_ edge:Side, _ mid:CGPoint, size:CGSize, screen s:CGRect) -> CGRect {
        let gap:CGFloat=10
        var x=mid.x-size.width/2, y=mid.y-size.height/2
        if edge == .left { x=s.minX+gap }
        if edge == .right { x=s.maxX-size.width-gap }
        if edge == .top { y=s.maxY-size.height-gap }
        if edge == .bottom { y=s.minY+gap }
        return fit(CGRect(origin:CGPoint(x:x,y:y),size:size),screen:s)
    }
}
extension CGRect { var centerPoint:CGPoint { CGPoint(x:midX,y:midY) } }

final class Look: ObservableObject {
    @Published var edge: Side?
    @Published var date = Calendar.current.startOfDay(for: Date())
    @Published var today = Calendar.current.startOfDay(for: Date())
    @Published var pinned = UserDefaults.standard.object(forKey:"pinned") as? Bool ?? true
    @Published var hiddenDock = UserDefaults.standard.object(forKey:"hiddenDock") as? Bool ?? false
    @Published var sound = UserDefaults.standard.object(forKey:"sound") as? Bool ?? false
    @Published var draft: Draft?
    @Published var pendingDelete: UUID?
    @Published var prefs = false
    @Published var history = false
    var isToday: Bool { Calendar.current.isDate(date, inSameDayAs:today) }
    func tick() {
        let now=Calendar.current.startOfDay(for:Date())
        if today != now {
            let followed = isToday
            today=now
            if followed && draft == nil { date=now }
        }
    }
    func moveDay(_ shift:Int) {
        if let next=Calendar.current.date(byAdding:.day,value:shift,to:date) { date=next }
    }
}
struct Draft: Identifiable {
    let id = UUID()
    let taskID: UUID?
    let date: Date
    var title: String
    var part: Part
}

private let ink = Color(red:0.18,green:0.17,blue:0.14)
private let carbon = Color(red:0.38,green:0.35,blue:0.28)
private let rule = Color(red:0.73,green:0.69,blue:0.59)
private let paperWhite = Color(red:0.995,green:0.980,blue:0.937)
private let deepPaper = Color(red:0.952,green:0.923,blue:0.855)
private let receiptHighlight = Color(red:0.97,green:0.82,blue:0.43)
// Register the bundled typeface only in this app; no Font Book installation.
private enum ReceiptTypography {
    static let name: String? = {
        guard let url=Bundle.main.url(forResource:"Yozai",withExtension:"ttf") else { return nil }
        _ = CTFontManagerRegisterFontsForURL(url as CFURL,.process,nil)
        guard NSFont(name:"Yozai-Regular",size:13) != nil else { return nil }
        return "Yozai-Regular"
    }()
    static func swift(_ size:CGFloat, fallback:Font) -> Font {
        guard let name else { return fallback }
        return .custom(name,fixedSize:size)
    }
    static func appKit(_ size:CGFloat) -> NSFont? {
        name.flatMap { NSFont(name:$0,size:size) }
    }
}
private func written(_ size:CGFloat,_ weight:Font.Weight = .regular)->Font {
    ReceiptTypography.swift(size,fallback:.system(size:size,weight:weight))
}
private func mono(_ size:CGFloat, _ weight:Font.Weight = .medium) -> Font {
    let fallback=Font.custom(weight == .medium ? "CourierNewPSMT" : "CourierNewPS-BoldMT",fixedSize:size)
    return ReceiptTypography.swift(size+1,fallback:fallback)
}
private func stamp(_ size:CGFloat) -> Font {
    ReceiptTypography.swift(size,fallback:.custom("AmericanTypewriter-Bold",fixedSize:size))
}
struct WavyCut: View {
    var body:some View {
        Canvas { ctx,size in
            var wave=Path()
            for x in stride(from:0.0,through:Double(size.width),by:0.7) {
                let y=Double(size.height)/2+sin(x*0.67)*0.9
                let a=CGPoint(x:x,y:y)
                if x == 0 { wave.move(to:a) } else { wave.addLine(to:a) }
            }
            ctx.stroke(wave,with:.color(rule.opacity(0.9)),lineWidth:0.65)
        }.frame(height:4).accessibilityHidden(true)
    }
}
struct PaperSwitch:View {
    let name:String
    let tip:String
    var active=false
    let action:()->Void
    @State private var hover=false
    var body:some View {
        Button(action:action) {
            Text(name).font(mono(9,.heavy)).tracking(0.4).foregroundColor(active ? ink : carbon)
                .padding(.horizontal,4).frame(height:22)
                .background(Capsule().fill(hover ? deepPaper.opacity(0.8) : .clear))
                .overlay(alignment:.bottom) {
                    if active { Rectangle().fill(ink.opacity(0.5)).frame(height:0.65).padding(.horizontal,4).padding(.bottom,4) }
                }.contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover=$0 }.help(tip).accessibilityLabel(tip)
    }
}

struct PaperEdge: Shape {
    func path(in r:CGRect) -> Path {
        let n=max(1,Int(r.width/7)), tooth=r.width/CGFloat(n)
        let d:CGFloat=3.7
        var p=Path(); p.move(to:CGPoint(x:r.minX,y:r.minY+d))
        for i in 0..<n {
            let x=r.minX+CGFloat(i)*tooth
            p.addLine(to:CGPoint(x:x+tooth/2,y:r.minY)); p.addLine(to:CGPoint(x:x+tooth,y:r.minY+d))
        }
        p.addLine(to:CGPoint(x:r.maxX,y:r.maxY-d))
        for i in 0..<n {
            let x=r.maxX-CGFloat(i)*tooth
            p.addLine(to:CGPoint(x:x-tooth/2,y:r.maxY)); p.addLine(to:CGPoint(x:x-tooth,y:r.maxY-d))
        }
        p.closeSubpath()
        return p
    }
}
struct PaperSkin: View {
    var body: some View {
        ZStack {
            LinearGradient(colors:[paperWhite,Color(red:0.979,green:0.951,blue:0.889),deepPaper],startPoint:.topLeading,endPoint:.bottomTrailing)
            Canvas { ctx, size in
                let count=Int(size.width*size.height/112)
                for i in 0..<count {
                    let x=Double((i*7417+11)%32749)/32749*size.width
                    let y=Double((i*15121+19)%32719)/32719*size.height
                    let d=i%7 == 0 ? 1.2 : 0.58
                    ctx.fill(Path(ellipseIn:CGRect(x:x,y:y,width:d,height:d)), with:.color(carbon.opacity(i%7 == 0 ? 0.14 : 0.075)))
                    if i%17 == 0 {
                        ctx.fill(Path(ellipseIn:CGRect(x:x,y:y,width:1.9,height:0.39)),with:.color(.white.opacity(0.38)))
                    }
                }
            }.accessibilityHidden(true)
        }.clipShape(PaperEdge())
    }
}
struct Perforation: View {
    var strong = false
    var body: some View {
        Canvas { ctx, size in
            var p=Path(); p.move(to:CGPoint(x:0,y:size.height/2)); p.addLine(to:CGPoint(x:size.width,y:size.height/2))
            ctx.stroke(p, with:.color(strong ? ink.opacity(0.8) : rule), style:StrokeStyle(lineWidth:strong ? 1.4 : 0.9,dash:strong ? [] : [2,3]))
        }.frame(height:strong ? 3 : 2).accessibilityHidden(true)
    }
}
struct Barcode: View {
    var seed:String
    var body: some View {
        Canvas { ctx, size in
            let bytes=Array(seed.utf8); let slots=96
            let unit=size.width/CGFloat(slots)
            var x=0
            while x < slots {
                let b=Int(bytes.isEmpty ? 17 : bytes[x % bytes.count])
                let width=1+(b+x*7)%3
                if x%3 != 1 || x<2 || x>slots-5 {
                    ctx.fill(Path(CGRect(x:CGFloat(x)*unit,y:0,width:CGFloat(min(width,slots-x))*unit,height:size.height)),with:.color(ink.opacity(0.88)))
                }
                x += width + 1
            }
        }.accessibilityHidden(true)
    }
}

class MouseZone: NSView {
    var down: ((CGPoint)->Void)?
    var drag: ((CGPoint)->Void)?
    var up: ((CGPoint,Bool)->Void)?
    private var start:CGPoint?
    private var moved=false
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor:.openHand) }
    override func mouseDown(with event:NSEvent) {
        let p=NSEvent.mouseLocation; start=p; moved=false; down?(p)
    }
    override func mouseDragged(with event:NSEvent) {
        let p=NSEvent.mouseLocation
        if let start, hypot(p.x-start.x,p.y-start.y)>3 { moved=true }
        if moved { drag?(p) }
    }
    override func mouseUp(with event:NSEvent) {
        up?(NSEvent.mouseLocation,moved); start=nil
    }
}

final class MiniBadgeView: MouseZone {
    var edge:Side = .left
    var tally=Tally(total:0,done:0) { didSet { syncLabel() } }
    var activate:(()->Void)?
    override var isFlipped: Bool { true }
    private let mark=NSColor(srgbRed:0.19,green:0.17,blue:0.12,alpha:1)
    private let muted=NSColor(srgbRed:0.39,green:0.33,blue:0.23,alpha:1)
    private let line=NSColor(srgbRed:0.66,green:0.57,blue:0.37,alpha:0.8)
    private let cream=NSColor(srgbRed:0.995,green:0.980,blue:0.935,alpha:1)
    private let warm=NSColor(srgbRed:0.966,green:0.933,blue:0.849,alpha:1)
    private let gold=NSColor(srgbRed:0.965,green:0.846,blue:0.53,alpha:1)
    private func syncLabel() {
        setAccessibilityElement(true); setAccessibilityRole(.button)
        setAccessibilityLabel("今日待办，已完成 \(tally.done) 项，共 \(tally.total) 项，点击展开")
        toolTip="今日完成 \(tally.done)/\(tally.total)。点一下展开，可沿屏幕边缘拖动。"
        needsDisplay=true
    }
    override func accessibilityPerformPress()->Bool { activate?(); return activate != nil }
    private func caption(_ text:String,at rect:CGRect,size:CGFloat,bold:Bool=false,digits:Bool=false,color:NSColor?=nil) {
        var size=size
        var style:[NSAttributedString.Key:Any]=[:]
        var actual:CGSize = .zero
        repeat {
            let w:NSFont.Weight=bold ? .semibold : .medium
            let font=ReceiptTypography.appKit(size) ?? (digits ? NSFont.monospacedDigitSystemFont(ofSize:size,weight:w) : NSFont.systemFont(ofSize:size,weight:w))
            style=[.font:font,.foregroundColor:color ?? mark]
            actual=(text as NSString).size(withAttributes:style)
            if actual.width <= rect.width || size <= 6 { break }
            size-=0.5
        } while true
        let point=CGPoint(x:floor(rect.midX-actual.width/2),y:floor(rect.midY-actual.height/2))
        (text as NSString).draw(at:point,withAttributes:style)
    }
    private func barcode(_ rect:CGRect) {
        mark.setFill()
        let bars:[CGFloat]=[1,2,1,1,2,3,1,2,1,2,2,1,2,1,3,1,2,1]
        let sum=bars.reduce(0,+)+CGFloat(bars.count-1)
        let u=rect.width/sum
        var x=rect.minX
        for w in bars {
            NSBezierPath(rect:CGRect(x:x,y:rect.minY,width:w*u,height:rect.height)).fill()
            x += (w+1)*u
        }
    }
    private func arrow(in r:CGRect) {
        let p=NSBezierPath()
        p.lineWidth=1.4; p.lineCapStyle = .round; p.lineJoinStyle = .round
        let x=r.midX, y=r.midY, s:CGFloat=3.1
        switch edge {
        case .left:
            p.move(to:CGPoint(x:x-s/2,y:y-s)); p.line(to:CGPoint(x:x+s/2,y:y)); p.line(to:CGPoint(x:x-s/2,y:y+s))
        case .right:
            p.move(to:CGPoint(x:x+s/2,y:y-s)); p.line(to:CGPoint(x:x-s/2,y:y)); p.line(to:CGPoint(x:x+s/2,y:y+s))
        case .top:
            p.move(to:CGPoint(x:x-s,y:y-s/2)); p.line(to:CGPoint(x:x,y:y+s/2)); p.line(to:CGPoint(x:x+s,y:y-s/2))
        case .bottom:
            p.move(to:CGPoint(x:x-s,y:y+s/2)); p.line(to:CGPoint(x:x,y:y-s/2)); p.line(to:CGPoint(x:x+s,y:y+s/2))
        }
        muted.setStroke(); p.stroke()
    }
    override func draw(_ dirtyRect:NSRect) {
        let r=bounds.insetBy(dx:0.8,dy:0.8)
        guard r.width>20,r.height>20 else { return }
        let d:CGFloat=2.6
        let n=max(4,Int(r.width/4.8)), step=r.width/CGFloat(n)
        let paper=NSBezierPath()
        paper.move(to:CGPoint(x:r.minX,y:r.minY+d))
        for i in 0..<n {
            let x=r.minX+CGFloat(i)*step
            paper.line(to:CGPoint(x:x+step/2,y:r.minY)); paper.line(to:CGPoint(x:x+step,y:r.minY+d))
        }
        paper.line(to:CGPoint(x:r.maxX,y:r.maxY-d))
        for i in 0..<n {
            let x=r.maxX-CGFloat(i)*step
            paper.line(to:CGPoint(x:x-step/2,y:r.maxY)); paper.line(to:CGPoint(x:x-step,y:r.maxY-d))
        }
        paper.close()
        NSGradient(starting:cream,ending:warm)?.draw(in:paper,angle:edge.vertical ? 15 : 88)
        line.setStroke(); paper.lineWidth=0.65; paper.stroke()

        let count="\(tally.done)/\(tally.total)"
        if edge.vertical {
            let w=r.width
            caption("今日",at:CGRect(x:r.minX,y:14,width:w,height:15),size:10,bold:true,color:muted)
            let highlight=CGRect(x:r.minX+3,y:38,width:w-6,height:21)
            gold.setFill(); NSBezierPath(roundedRect:highlight,xRadius:3,yRadius:3).fill()
            caption(count,at:highlight.insetBy(dx:1.1,dy:0),size:12,bold:true,digits:true)
            barcode(CGRect(x:r.midX-8.5,y:74,width:17,height:14))
            arrow(in:CGRect(x:r.minX,y:96,width:w,height:17))
        } else {
            let h=r.height
            caption("TODAY'S RECEIPT",at:CGRect(x:r.minX+8,y:r.minY,width:86,height:h),size:8,bold:true,color:muted)
            let highlight=CGRect(x:r.minX+97,y:r.midY-7,width:42,height:14)
            gold.withAlphaComponent(0.40).setFill(); NSBezierPath(rect:highlight).fill()
            caption(count+" DONE",at:highlight.insetBy(dx:1,dy:0),size:8,bold:true,digits:true)
            barcode(CGRect(x:r.maxX-57,y:r.midY-5,width:31,height:10))
            arrow(in:CGRect(x:r.maxX-24,y:r.minY,width:17,height:h))
        }
    }
}


struct Grip: NSViewRepresentable {
    let down:(CGPoint)->Void
    let drag:(CGPoint)->Void
    let up:(CGPoint,Bool)->Void
    func makeNSView(context:Context)->MouseZone { MouseZone(frame:.zero) }
    func updateNSView(_ v:MouseZone, context:Context) { v.down=down; v.drag=drag; v.up=up }
}
struct SmallControl: View {
    let icon:String
    let tip:String
    var selected=false
    let action:()->Void
    @State private var hover=false
    var body: some View {
        Button(action:action) {
            Image(systemName:icon).font(.system(size:12,weight:.semibold))
                .foregroundColor(selected ? ink : carbon)
                .frame(width:27,height:26)
                .background(RoundedRectangle(cornerRadius:5).fill(hover || selected ? receiptHighlight.opacity(selected ? 0.72 : 0.38) : .clear))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover=$0 }.help(tip).accessibilityLabel(tip)
    }
}
struct LineItem: View {
    let item:TaskLine
    let toggle:()->Void
    let edit:()->Void
    let remove:()->Void
    @State private var hover=false
    var body: some View {
        HStack(alignment:.center,spacing:8) {
            Button(action:toggle) {
                ZStack {
                    Circle().strokeBorder(item.part.pigment,lineWidth:1.1).frame(width:13,height:13)
                    if item.isDone {
                        Circle().fill(item.part.pigment).frame(width:13,height:13)
                        Image(systemName:"checkmark").font(.system(size:8,weight:.heavy)).foregroundColor(paperWhite)
                    }
                }.frame(width:19,height:25).contentShape(Rectangle())
            }.buttonStyle(.plain).help(item.isDone ? "标为未完成" : "标为完成").accessibilityLabel(item.isDone ? "标为未完成" : "标为完成")
            Text(item.title).font(written(13,.medium)).foregroundColor(item.isDone ? carbon : ink)
                .strikethrough(item.isDone,color:carbon.opacity(0.7)).fixedSize(horizontal:false,vertical:true)
                .frame(maxWidth:.infinity,alignment:.leading).accessibilityLabel(item.title)
            if let finished=item.finished, !hover {
                Text(finished,style:.time).font(mono(9)).foregroundColor(carbon)
            }
            Menu {
                Button("编辑",action:edit)
                Button(item.isDone ? "标为未完成" : "标为完成",action:toggle)
                Divider()
                Button("删除…",role:.destructive,action:remove)
            } label: {
                Image(systemName:"ellipsis").font(.system(size:12,weight:.bold)).foregroundColor(carbon)
                    .frame(width:19,height:22)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("更多操作").help("更多操作")
        }.padding(.horizontal,5).padding(.vertical,1)
            .background(RoundedRectangle(cornerRadius:4).fill(hover ? receiptHighlight.opacity(0.23) : .clear))
            .onHover { hover=$0 }
            .contextMenu {
                Button("编辑",action:edit)
                Button(item.isDone ? "标为未完成" : "标为完成",action:toggle)
                Button("删除…",role:.destructive,action:remove)
            }
    }
}

struct EditorCard: View {
    let draft:Draft
    let cancel:()->Void
    let save:(String,Part)->Bool
    @State private var value:String
    @State private var part:Part
    @State private var failed=false
    @FocusState private var focused:Bool
    init(draft:Draft,cancel:@escaping()->Void,save:@escaping(String,Part)->Bool) {
        self.draft=draft; self.cancel=cancel; self.save=save
        _value=State(initialValue:draft.title); _part=State(initialValue:draft.part)
    }
    private var valid:Bool { !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && value.count<=140 }
    private func submit() { if valid && !save(value,part) { failed=true } }
    var body:some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Text(draft.taskID == nil ? "添一项待办" : "修改待办").font(written(17,.bold)).foregroundColor(ink)
                Spacer()
                SmallControl(icon:"xmark",tip:"取消",action:cancel)
            }
            TextField("写下要做的事",text:$value).font(written(14))
                .textFieldStyle(.roundedBorder).focused($focused).onSubmit(submit)
            HStack {
                ForEach(Part.allCases) { choice in
                    Button { part=choice } label: {
                        Label(choice.name,systemImage:choice.symbol).font(written(11,.semibold))
                            .foregroundColor(choice.pigment).padding(.horizontal,8).padding(.vertical,6)
                            .background(Capsule().fill(choice == part ? receiptHighlight.opacity(0.64) : deepPaper.opacity(0.55)))
                    }.buttonStyle(.plain).accessibilityAddTraits(choice == part ? .isSelected : [])
                }
            }
            if failed || value.count>140 {
                Text(value.count>140 ? "请控制在 140 字以内。" : "没有保存成功，请重试。").font(written(11)).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("取消",action:cancel).keyboardShortcut(.cancelAction)
                Button("保存",action:submit).tint(Color(red:0.33,green:0.42,blue:0.32))
                    .keyboardShortcut(.defaultAction).disabled(!valid)
            }
        }.padding(17).background(RoundedRectangle(cornerRadius:12).fill(paperWhite))
        .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(rule,lineWidth:0.8))
        .shadow(color:.black.opacity(0.17),radius:13,x:0,y:6)
        .onAppear { DispatchQueue.main.async { focused=true } }
    }
}

struct ReceiptFace: View {
    @ObservedObject var ledger:Ledger
    @ObservedObject var look:Look
    let desk:Desk
    private var period:[TaskLine] { ledger.tasks(look.date) }
    private var counts:Tally { period.tally }
    private static let dayStamp: DateFormatter = {
        let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX"); f.dateFormat="yyyy.MM.dd"; return f
    }()
    private static let weekday: DateFormatter = {
        let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX"); f.dateFormat="EEEE"; return f
    }()
    private var serial:String { String(format:"%03d",Calendar.current.ordinality(of:.day,in:.year,for:look.date) ?? 1) }
    var body:some View {
        GeometryReader { g in
            full(condensed:g.size.height<510)
        }.background(PaperSkin()).font(written(12)).preferredColorScheme(.light)
    }
    func full(condensed:Bool)->some View {
        ZStack {
            VStack(spacing:0) {
                heading()
                Perforation().padding(.top,4)
                dayHeading(condensed:condensed)
                Perforation()
                taskList()
                addTaskButton()
                footer(condensed:condensed)
            }.padding(.horizontal,18)
            modalLayer()
        }
    }
    func heading()->some View {
        HStack(spacing:1) {
            HStack(spacing:5) {
                Image(systemName:"line.3.horizontal").font(.system(size:8,weight:.semibold))
                Text("THERMAL").font(mono(9,.heavy)).tracking(1.1)
            }.foregroundColor(ink).frame(maxWidth:.infinity,alignment:.leading)
                .frame(height:25).overlay(desk.grip.accessibilityHidden(true))
                .help("拖动纸票，靠近屏幕边缘收起")
            PaperSwitch(name:"PIN",tip:look.pinned ? "取消置顶" : "置顶",active:look.pinned) { desk.setPin(!look.pinned) }
            PaperSwitch(name:"SOUND",tip:look.sound ? "关闭提示音" : "开启提示音",active:look.sound) { desk.setSound(!look.sound) }
            PaperSwitch(name:"LOG",tip:"历史清单",active:look.history) { look.history=true }
            Spacer().frame(width:4)
            SmallControl(icon:"ellipsis",tip:"设置",selected:look.prefs) { look.prefs=true }.frame(width:21)
            SmallControl(icon:"minus",tip:"收到屏幕边缘") { desk.collapseNearest() }.frame(width:21)
        }.padding(.top,11)
    }
    func dayHeading(condensed:Bool)->some View {
        HStack(spacing:1) {
            SmallControl(icon:"chevron.left",tip:"上一天") { look.moveDay(-1) }.frame(width:22)
            Spacer(minLength:0)
            VStack(spacing:6) {
                Image(systemName:"receipt").font(.system(size:12,weight:.medium)).foregroundColor(ink)
                Text(look.isToday ? "TODAY'S RECEIPT" : "DAILY RECEIPT")
                    .font(mono(9,.semibold)).tracking(2.8).foregroundColor(carbon)
                Text(Self.dayStamp.string(from:look.date))
                    .font(stamp(condensed ? 26 : 30)).tracking(0.2).foregroundColor(ink)
                    .padding(.horizontal,3)
                    .background(alignment:.bottom) { Rectangle().fill(receiptHighlight.opacity(0.82)).frame(height:8).offset(y:-3).rotationEffect(.degrees(-0.9)) }
                HStack(spacing:9) {
                    Text(Self.weekday.string(from:look.date).uppercased())
                    Text("·").foregroundColor(rule)
                    if look.isToday { Text("NO.\(serial)") }
                    else { Button("回到今天") { look.date=look.today }.buttonStyle(.plain).foregroundColor(.accentColor) }
                }.font(mono(8,.bold)).tracking(1.15).foregroundColor(carbon)
            }.padding(.vertical,condensed ? 6 : 7)
            Spacer(minLength:0)
            SmallControl(icon:"chevron.right",tip:"下一天") { look.moveDay(1) }.frame(width:22)
        }
    }
    @ViewBuilder func taskList()->some View {
        if let issue=ledger.issue { Text(issue).font(written(10,.semibold)).foregroundColor(.red).frame(maxWidth:.infinity,alignment:.leading).padding(.top,5) }
        ScrollView {
            VStack(spacing:9) {
                ForEach(Part.allCases) { part in section(part) }
            }.padding(.vertical,7)
        }
        .scrollIndicators(.never)
    }
    func addTaskButton()->some View {
        Button { desk.edit(nil) } label: {
            HStack(spacing:6) {
                Image(systemName:"plus").font(.system(size:9,weight:.semibold))
                Text("添加待办").font(written(12,.medium))
                Spacer()
                Text("⌘N").font(mono(9))
            }.foregroundColor(carbon).padding(.horizontal,6).padding(.vertical,6)
                .contentShape(Rectangle()).overlay(alignment:.bottom) { Perforation() }
        }.buttonStyle(.plain).padding(.bottom,9).accessibilityLabel("添加待办")
    }
    @ViewBuilder func modalLayer()->some View {
        if let draft=look.draft { ZStack {
            scrim()
            EditorCard(draft:draft,cancel:{ look.draft=nil },save:{ title,part in
                let ok=ledger.save(title:title,part:part,id:draft.taskID,date:draft.date)
                if ok { look.draft=nil }
                return ok
            }).id(draft.id).padding(.horizontal,17)
        }} else if let id=look.pendingDelete { ZStack {
            scrim()
            deleteCard(id:id)
        }} else if look.prefs { ZStack {
            scrim()
            preferencesCard()
        }} else if look.history { ZStack {
            scrim()
            historyCard()
        }}
    }
    func deleteCard(id:UUID)->some View {
        popup("删除这项待办？",close:{ look.pendingDelete=nil }) {
            Text("仅删除清单里的这一项。").font(written(12)).foregroundColor(carbon)
            HStack {
                Spacer()
                Button("取消") { look.pendingDelete=nil }.keyboardShortcut(.cancelAction)
                Button("删除",role:.destructive) {
                    if ledger.delete(id,look.date) { look.pendingDelete=nil }
                }
            }
        }
    }
    func preferencesCard()->some View {
        popup("小票设置",close:{ look.prefs=false }) {
            Toggle("窗口置顶",isOn:Binding(get:{look.pinned},set:{desk.setPin($0)}))
            Toggle("隐藏程序坞图标",isOn:Binding(get:{look.hiddenDock},set:{desk.setDock($0)}))
            Toggle("完成时播放提示音",isOn:Binding(get:{look.sound},set:{desk.setSound($0)}))
            Text("菜单栏小票图标始终可用。待办保存在这台 Mac。").font(written(11)).foregroundColor(carbon)
            HStack {
                Button("隐藏小票") { look.prefs=false; desk.hide() }
                Spacer()
                Button("完成") { look.prefs=false }.keyboardShortcut(.defaultAction)
            }
        }
    }
    func historyCard()->some View {
        popup("历史清单",close:{ look.history=false }) {
            Button("回到今天") { look.date=look.today; look.history=false }.buttonStyle(.plain).foregroundColor(.accentColor)
            if ledger.days.isEmpty {
                Text("有待办的日期会出现在这里。").font(written(12)).foregroundColor(carbon)
            } else {
                ScrollView {
                    VStack(spacing:3) {
                        ForEach(ledger.days.keys.sorted(by:>),id:\.self) { key in
                            let count=ledger.days[key,default:[]].tally
                            Button {
                                if let day=Desk.dateFromKey(key) { look.date=day; look.history=false }
                            } label: {
                                HStack {
                                    Text(key).font(mono(11,.semibold)); Spacer()
                                    Text("\(count.done)/\(count.total)").font(mono(10))
                                }.foregroundColor(ink).padding(7).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Perforation()
                        }
                    }
                }.scrollIndicators(.never).frame(maxHeight:234)
            }
        }
    }
    func section(_ part:Part)->some View {
        let list=period.filter { $0.part==part }
        return VStack(alignment:.leading,spacing:4) {
            HStack(spacing:5) {
                Image(systemName:part.symbol).font(.system(size:11,weight:.semibold)).frame(width:15)
                Text(part.english).font(mono(10,.heavy)).tracking(1.15).help(part.name)
                WavyCut().padding(.horizontal,3)
                Text("\(list.tally.done)/\(list.count)").font(mono(9,.heavy))
                SmallControl(icon:"plus",tip:"添加\(part.name)待办") { desk.edit(nil,part:part) }.frame(width:20)
            }.foregroundColor(ink).frame(height:22).accessibilityLabel(part.name)
            if list.isEmpty {
                Text("还没有待办").font(written(11)).foregroundColor(carbon.opacity(0.8))
                    .padding(.leading,22).frame(height:18)
            } else {
                ForEach(list) { item in
                    LineItem(item:item,toggle:{
                        if ledger.toggle(item.id,look.date), !item.isDone, look.sound { NSSound(named:"Tink")?.play() }
                    },edit:{ desk.edit(item) },remove:{ look.pendingDelete=item.id })
                }
            }
            Perforation().padding(.top,3)
        }
    }
    func totalLine(_ name:String, _ value:String)->some View {
        HStack(spacing:5) {
            Text(name).tracking(0.7).fixedSize()
            Perforation()
            Text(value).fixedSize()
        }.font(mono(9,.semibold)).foregroundColor(carbon)
    }
    func footer(condensed:Bool)->some View {
        VStack(spacing:3) {
            Perforation(strong:true)
            HStack(alignment:.center) {
                VStack(alignment:.leading,spacing:1) {
                    Text("TOTAL").font(mono(12,.heavy)).tracking(1.15).foregroundColor(ink)
                    Text("\(counts.done)/\(counts.total) DONE").font(mono(8,.semibold)).tracking(1.1).foregroundColor(carbon)
                }
                Spacer()
                Text("\(counts.percent)%").font(stamp(condensed ? 28 : 34)).foregroundColor(ink)
                    .padding(.horizontal,3)
                    .background(alignment:.bottom) { Rectangle().fill(receiptHighlight.opacity(0.84)).frame(height:9).offset(y:-2).rotationEffect(.degrees(-1.6)) }
                    .accessibilityLabel("完成率 \(counts.percent)%")
            }.padding(.vertical,3)
            if !condensed {
                totalLine("TOTAL TASKS","\(counts.total)")
                totalLine("COMPLETED","\(counts.done)")
                totalLine("REMAINING","\(counts.remaining)")
                totalLine("COMPLETION","\(counts.percent)%")
            }
            Perforation().padding(.top,4)
            Barcode(seed:Ledger.key(look.date)+serial).frame(width:128,height:condensed ? 14 : 19)
                .padding(.top,4)
            Text(Ledger.key(look.date).replacingOccurrences(of:"-",with:"")+serial)
                .font(mono(7,.bold)).tracking(1).foregroundColor(carbon)
            Text("ONE DAY, ONE LINE.").font(mono(7,.semibold)).tracking(1.9).foregroundColor(carbon).padding(.bottom,9)
        }
    }
    func scrim()->some View { Rectangle().fill(ink.opacity(0.21)).ignoresSafeArea().accessibilityHidden(true) }
    func popup<V:View>(_ name:String,close:@escaping()->Void,@ViewBuilder content:()->V)->some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(name).font(written(16,.bold)).foregroundColor(ink)
                Spacer()
                SmallControl(icon:"xmark",tip:"关闭",action:close)
            }
            content()
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
        .background(RoundedRectangle(cornerRadius:12).fill(paperWhite))
        .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(rule,lineWidth:0.8))
        .shadow(color:.black.opacity(0.16),radius:12,x:0,y:5)
        .padding(.horizontal,17)
    }
}

final class ReceiptWindow:NSPanel {
    override var canBecomeKey:Bool { true }
    override var canBecomeMain:Bool { true }
}
final class Desk:NSObject,NSApplicationDelegate {
    let look=Look()
    let ledger:Ledger
    var window:ReceiptWindow?
    var item:NSStatusItem?
    var tickTimer:Timer?
    var dragOrigin=CGPoint.zero
    var dragStart=CGPoint.zero
    let paperSize=CGSize(width:310,height:585)
    struct Peek {
        let side:Side
        let center:CGPoint
    }
    private(set) var peek:Peek?
    private var localMouseMonitor:Any?
    private var outsideMouseMonitor:Any?
    let offscreen:Bool
    init(folder:URL, offscreen:Bool=false) { ledger=Ledger(folder); self.offscreen=offscreen; super.init() }
    static func dateFromKey(_ key:String)->Date? {
        let a=key.split(separator:"-").compactMap { Int($0) }
        guard a.count==3 else { return nil }
        return Calendar.current.date(from:DateComponents(year:a[0],month:a[1],day:a[2]))
    }
    func buildWindow(_ rect:CGRect)->ReceiptWindow {
        let panel=ReceiptWindow(contentRect:rect,styleMask:[.borderless],backing:.buffered,defer:false)
        panel.isOpaque=false; panel.backgroundColor = .clear
        panel.hasShadow=true; panel.isReleasedWhenClosed=false; panel.hidesOnDeactivate=false
        panel.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary]
        panel.title="纸上今日"
        panel.level=look.pinned ? .floating : .normal
        panel.setFrame(rect,display:false)
        installFace(in:panel,edge:look.edge)
        return panel
    }
    func installFace(in panel:ReceiptWindow,edge:Side?) {
        let frame=CGRect(origin:.zero,size:panel.frame.size)
        let face:NSView
        if let edge {
            let mini=MiniBadgeView(frame:frame)
            mini.edge=edge
            mini.tally=ledger.tasks(look.today).tally
            mini.down={ [weak self] in self?.start($0) }
            mini.drag={ [weak self] in self?.move($0) }
            mini.up={ [weak self] in self?.finish($0,$1) }
            mini.activate={ [weak self] in self?.expand(temporary:true) }
            face=mini
        } else {
            let host=NSHostingView(rootView:ReceiptFace(ledger:ledger,look:look,desk:self))
            host.frame=frame
            face=host
        }
        face.autoresizingMask=[.width,.height]
        panel.contentView=face
        panel.invalidateShadow()
    }
    func refreshToday() {
        look.tick()
        if let mini=window?.contentView as? MiniBadgeView {
            let now=ledger.tasks(look.today).tally
            if mini.tally.done != now.done || mini.tally.total != now.total { mini.tally=now }
        }
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        installMenus()
        let status=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        status.button?.image=NSImage(systemSymbolName:"list.bullet.rectangle",accessibilityDescription:"纸上今日")
        status.button?.toolTip="纸上今日 · 小票待办"
        let menu=NSMenu()
        menu.addItem(menuItem("显示小票",#selector(showFromMenu)))
        menu.addItem(menuItem("添加待办",#selector(addFromMenu)))
        menu.addItem(menuItem("隐藏小票",#selector(hideFromMenu)))
        menu.addItem(.separator())
        menu.addItem(menuItem("设置…",#selector(settingsFromMenu)))
        menu.addItem(menuItem("退出纸上今日",#selector(quit)))
        status.menu=menu; item=status
        NSApp.setActivationPolicy(look.hiddenDock ? .accessory : .regular)
        let s=screenAt(NSEvent.mouseLocation)
        let u=UserDefaults.standard
        let savedFrame=u.string(forKey:"paperFrame").map(NSRectFromString)
        let savedCenter=u.string(forKey:"chipCenter").map(NSPointFromString)
        if let name=u.string(forKey:"edge"), let edge=Side(rawValue:name) {
            look.edge=edge
            let center=savedCenter ?? s.centerPoint
            window=buildWindow(Snap.chip(edge,center,screenAt(center)))
        } else {
            let base=CGRect(x:s.maxX-paperSize.width-40,y:s.maxY-paperSize.height-22,width:paperSize.width,height:paperSize.height)
            let original=savedFrame.flatMap { f -> CGRect? in
                guard NSScreen.screens.contains(where:{ $0.visibleFrame.intersects(f) }) else { return nil }
                return CGRect(x:f.midX-paperSize.width/2,y:f.maxY-paperSize.height,width:paperSize.width,height:paperSize.height)
            } ?? base
            window=buildWindow(Snap.fit(original,screen:screenAt(original.centerPoint)))
        }
        show(activate:false)
        tickTimer=Timer.scheduledTimer(withTimeInterval:20,repeats:true) { [weak self] _ in self?.refreshToday() }
        NotificationCenter.default.addObserver(self,selector:#selector(screenDidChange),name:NSApplication.didChangeScreenParametersNotification,object:nil)
    }
    func installMenus() {
        let main=NSMenu()
        let app=NSMenuItem()
        let appMenu=NSMenu()
        appMenu.addItem(menuItem("设置…",#selector(settingsFromMenu),","))
        appMenu.addItem(.separator())
        appMenu.addItem(menuItem("退出纸上今日",#selector(quit),"q"))
        app.submenu=appMenu; main.addItem(app)
        let file=NSMenuItem()
        let fileMenu=NSMenu(title:"小票")
        fileMenu.addItem(menuItem("添加待办",#selector(addFromMenu),"n"))
        fileMenu.addItem(menuItem("隐藏小票",#selector(hideFromMenu),"w"))
        file.submenu=fileMenu; main.addItem(file)
        let edit=NSMenuItem()
        let editMenu=NSMenu(title:"编辑")
        editMenu.addItem(withTitle:"撤销", action:Selector(("undo:")),keyEquivalent:"z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle:"剪切",action:#selector(NSText.cut(_:)),keyEquivalent:"x")
        editMenu.addItem(withTitle:"复制",action:#selector(NSText.copy(_:)),keyEquivalent:"c")
        editMenu.addItem(withTitle:"粘贴",action:#selector(NSText.paste(_:)),keyEquivalent:"v")
        editMenu.addItem(withTitle:"全选",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        edit.submenu=editMenu; main.addItem(edit)
        NSApp.mainMenu=main
    }
    func menuItem(_ title:String,_ action:Selector,_ key:String="")->NSMenuItem {
        let row=NSMenuItem(title:title,action:action,keyEquivalent:key); row.target=self; return row
    }
    func screenAt(_ p:CGPoint)->CGRect {
        (NSScreen.screens.first { $0.frame.contains(p) } ?? window?.screen ?? NSScreen.main)?.visibleFrame ?? CGRect(x:0,y:0,width:1440,height:900)
    }
    func show(activate:Bool=true) {
        if offscreen { return }
        refreshToday()
        if activate { NSApp.activate(ignoringOtherApps:true); window?.makeKeyAndOrderFront(nil) }
        else { window?.orderFrontRegardless() }
    }
    func hide() {
        if let peek, look.draft == nil && look.pendingDelete == nil {
            collapse(peek.side,peek.center,screenAt(peek.center))
        }
        window?.orderOut(nil)
    }
    func setPin(_ value:Bool) { look.pinned=value; window?.level=value ? .floating : .normal; UserDefaults.standard.set(value,forKey:"pinned") }
    func setDock(_ value:Bool) {
        guard NSApp.setActivationPolicy(value ? .accessory : .regular) else { return }
        look.hiddenDock=value; UserDefaults.standard.set(value,forKey:"hiddenDock")
        show()
    }
    func setSound(_ value:Bool) { look.sound=value; UserDefaults.standard.set(value,forKey:"sound") }
    func edit(_ line:TaskLine?,part:Part?=nil) {
        if look.edge != nil { expand() }
        guard look.draft == nil else { show(); return }
        look.prefs=false; look.history=false; look.pendingDelete=nil
        look.draft=Draft(taskID:line?.id,date:look.date,title:line?.title ?? "",part:line?.part ?? part ?? .at())
        show()
    }
    @objc func showFromMenu() {
        if look.edge != nil { expand() }
        else {
            if peek != nil { stopPeek(); saveFrame() }
            show()
        }
    }
    @objc func addFromMenu() { edit(nil) }
    @objc func hideFromMenu() { hide() }
    @objc func settingsFromMenu() { showFromMenu(); look.prefs=true }
    @objc func quit() { stopPeek(); NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification:Notification) { stopPeek() }
    @objc func screenDidChange() {
        guard let window else { return }
        let center=window.frame.centerPoint, s=screenAt(center)
        if let e=look.edge { window.setFrame(Snap.chip(e,center,s),display:true) }
        else { window.setFrame(Snap.fit(window.frame,screen:s),display:true) }
        saveFrame()
    }
    func saveFrame() {
        guard !offscreen, peek == nil, let window else { return }
        let u=UserDefaults.standard
        if let edge=look.edge {
            u.set(edge.rawValue,forKey:"edge")
            u.set(NSStringFromPoint(window.frame.centerPoint),forKey:"chipCenter")
        } else {
            u.removeObject(forKey:"edge")
            u.set(NSStringFromRect(window.frame),forKey:"paperFrame")
        }
    }
    func collapseNearest() {
        guard let window else { return }
        let f=window.frame,s=screenAt(f.centerPoint)
        if let peek { collapse(peek.side,peek.center,screenAt(peek.center)); return }
        let values:[(Side,CGFloat)]=[(.left,abs(f.minX-s.minX)),(.right,abs(f.maxX-s.maxX)),(.bottom,abs(f.minY-s.minY)),(.top,abs(f.maxY-s.maxY))]
        if let side=values.min(by:{$0.1<$1.1})?.0 { collapse(side,f.centerPoint,s) }
    }
    func collapse(_ edge:Side,_ point:CGPoint,_ screen:CGRect) {
        guard let window else { return }
        stopPeek()
        look.history=false; look.prefs=false
        look.edge=edge
        window.setFrame(Snap.chip(edge,point,screen),display:false)
        installFace(in:window,edge:edge)
        if !offscreen { window.displayIfNeeded() }
        saveFrame()
    }
    func expand(temporary:Bool=false) {
        guard let window, let edge=look.edge else { return }
        let p=window.frame.centerPoint, s=screenAt(p)
        if temporary { peek=Peek(side:edge,center:p) } else { stopPeek() }
        look.edge=nil
        window.setFrame(Snap.paper(edge,p,size:paperSize,screen:s),display:false)
        installFace(in:window,edge:nil)
        if !offscreen { window.displayIfNeeded() }
        saveFrame(); show()
        if temporary { startPeekMonitors() }
    }
    private func startPeekMonitors() {
        guard !offscreen, peek != nil else { return }
        let mask:NSEvent.EventTypeMask=[.leftMouseDown,.rightMouseDown,.otherMouseDown]
        localMouseMonitor=NSEvent.addLocalMonitorForEvents(matching:mask) { [weak self] event in
            guard let self, event.window !== self.window else { return event }
            let point=event.window?.convertPoint(toScreen:event.locationInWindow) ?? event.locationInWindow
            self.handleOutsidePress(at:point)
            return event
        }
        outsideMouseMonitor=NSEvent.addGlobalMonitorForEvents(matching:mask) { [weak self] event in
            let point=event.window?.convertPoint(toScreen:event.locationInWindow) ?? event.locationInWindow
            self?.handleOutsidePress(at:point)
        }
    }
    private func stopPeek() {
        if let monitor=localMouseMonitor { localMouseMonitor=nil; NSEvent.removeMonitor(monitor) }
        if let monitor=outsideMouseMonitor { outsideMouseMonitor=nil; NSEvent.removeMonitor(monitor) }
        peek=nil
    }
    func handleOutsidePress(at point:CGPoint) {
        guard let peek, let window, look.edge == nil, look.draft == nil, look.pendingDelete == nil,
              !window.frame.contains(point) else { return }
        collapse(peek.side,peek.center,screenAt(peek.center))
    }
    var grip:Grip { Grip(down:{[weak self] in self?.start($0)},drag:{[weak self] in self?.move($0)},up:{[weak self] in self?.finish($0,$1)}) }
    func start(_ point:CGPoint) { dragStart=point; dragOrigin=window?.frame.origin ?? .zero }
    func move(_ point:CGPoint) {
        guard let window else { return }
        let x=dragOrigin.x+point.x-dragStart.x, y=dragOrigin.y+point.y-dragStart.y
        if let e=look.edge {
            let s=window.screen?.visibleFrame ?? screenAt(dragStart)
            window.setFrameOrigin(Snap.chip(e,CGRect(origin:CGPoint(x:x,y:y),size:window.frame.size).centerPoint,s).origin)
        } else { window.setFrameOrigin(CGPoint(x:x,y:y)) }
    }
    func finish(_ point:CGPoint,_ moved:Bool) {
        guard let window else { return }
        if look.edge != nil {
            if moved { saveFrame() } else { expand(temporary:true) }
        } else if moved {
            stopPeek()
            let s=screenAt(point), f=window.frame
            if let edge=Snap.closeEdge(f,s) {
                collapse(edge,f.centerPoint,s)
            } else if let edge=Snap.closeEdge(CGRect(x:point.x-1,y:point.y-1,width:2,height:2),s,tolerance:14) {
                collapse(edge,f.centerPoint,s)
            } else {
                window.setFrame(Snap.fit(f,screen:s),display:true); saveFrame()
            }
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        showFromMenu(); return true
    }
}

@main struct PaperToday {
    static func fail(_ condition:@autoclosure ()->Bool,_ label:String) {
        guard condition() else { fputs("FAIL: \(label)\n",stderr); exit(1) }
    }
    static func checks() throws {
        let tmp=FileManager.default.temporaryDirectory.appendingPathComponent("PaperToday-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at:tmp) }
        let day=DeckTestDate(2026,12,10), old=DeckTestDate(2026,12,9)
        let book=Ledger(tmp)
        fail(book.tasks(day).tally.percent==0,"empty")
        fail(!book.save(title:"  ",part:.morning,id:nil,date:day),"blank")
        fail(!book.save(title:String(repeating:"猫",count:141),part:.morning,id:nil,date:day),"length")
        fail(book.save(title:"  买猫粮  ",part:.morning,id:nil,date:day),"add")
        fail(book.save(title:"读两页书",part:.evening,id:nil,date:day),"another task")
        fail(book.save(title:"复盘",part:.afternoon,id:nil,date:old),"separate dates")
        let i=book.tasks(day)[0].id
        fail(book.tasks(day)[0].title=="买猫粮","trim")
        fail(book.toggle(i,day) && book.tasks(day).tally.percent==50,"complete and count")
        fail(book.save(title:"买新猫粮",part:.afternoon,id:i,date:day),"edit")
        let reload=Ledger(tmp)
        fail(reload.tasks(day)[0].part == .afternoon && reload.tasks(day)[0].isDone,"persistent edit and done")
        fail(reload.tasks(old).count == 1 && reload.tasks(day).count == 2,"date history")
        fail(reload.toggle(i,day) && reload.tasks(day).tally.done == 0,"undo completion")
        fail(reload.delete(i,day) && Ledger(tmp).tasks(day).count==1,"persistent delete")
        try Data("corrupt".utf8).write(to:book.file)
        let rescued=Ledger(tmp)
        fail(rescued.issue != nil && rescued.tasks(old).count==1,"backup recovery")
        try Data("corrupt".utf8).write(to:book.backup)
        fail(!Ledger(tmp).save(title:"do not overwrite",part:.morning,id:nil,date:day),"double corruption read-only")
        let rect=CGRect(x:-1024,y:60,width:1024,height:740), mid=CGPoint(x:-500,y:440)
        let size=CGSize(width:357,height:627)
        for e in Side.allCases {
            let chip=Snap.chip(e,mid,rect)
            fail(rect.contains(chip),"chip inside \(e)")
            fail(Snap.closeEdge(chip,rect)==e,"detect \(e)")
            fail(rect.contains(Snap.paper(e,chip.centerPoint,size:size,screen:rect)),"expanded inside \(e)")
        }
        fail(Tally(total:3,done:2).percent==67,"round")
        print("PASS: persistence, add/edit/delete, completion, dates, backup, and all four snap edges")
    }
    static func DeckTestDate(_ y:Int,_ m:Int,_ d:Int)->Date {
        Calendar.current.date(from:DateComponents(year:y,month:m,day:d,hour:12))!
    }
    static func preview(_ path:String) throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("PaperToday-preview-\(UUID())")
        defer { try? FileManager.default.removeItem(at:root) }
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let desk=Desk(folder:root,offscreen:true)
        let day=DeckTestDate(2026,12,10)
        desk.look.today=day; desk.look.date=day
        desk.ledger.save(title:"给猫咪换水 · 500 mL",part:.morning,id:nil,date:day)
        desk.ledger.save(title:"整理 12 月照片 · Photo Log",part:.afternoon,id:nil,date:day)
        desk.ledger.save(title:"散步 30 min",part:.evening,id:nil,date:day)
        desk.ledger.toggle(desk.ledger.tasks(day)[0].id,day)
        let panel=desk.buildWindow(CGRect(origin:.zero,size:desk.paperSize))
        guard let view=panel.contentView else { throw NSError(domain:"Preview",code:1) }
        view.layoutSubtreeIfNeeded()
        let image=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(view.bounds.width*2),pixelsHigh:Int(view.bounds.height*2),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)
        guard let image else { throw NSError(domain:"Preview",code:2) }
        image.size=view.bounds.size
        view.cacheDisplay(in:view.bounds,to:image)
        guard let png=image.representation(using:.png,properties:[:]) else { throw NSError(domain:"Preview",code:3) }
        try png.write(to:URL(fileURLWithPath:path))
        print("PASS: offscreen paper rendered in native view")
    }

    static func miniPreview(_ path:String) throws {
        let tmp=FileManager.default.temporaryDirectory.appendingPathComponent("PaperToday-mini-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at:tmp) }
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let desk=Desk(folder:tmp,offscreen:true)
        let day=desk.look.today
        desk.ledger.save(title:"测试一",part:.morning,id:nil,date:day)
        desk.ledger.save(title:"测试二",part:.afternoon,id:nil,date:day)
        desk.ledger.save(title:"测试三",part:.evening,id:nil,date:day)
        desk.ledger.toggle(desk.ledger.tasks(day)[0].id,day)
        desk.ledger.toggle(desk.ledger.tasks(day)[1].id,day)
        let s=desk.screenAt(NSEvent.mouseLocation)
        let panel=desk.buildWindow(Snap.fit(CGRect(origin:s.centerPoint,size:desk.paperSize),screen:s))
        desk.window=panel
        let dir=URL(fileURLWithPath:path)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let mid=s.centerPoint
        for edge in Side.allCases {
            desk.collapse(edge,mid,s)
            guard let v=panel.contentView as? MiniBadgeView else { throw NSError(domain:"mini-host",code:1) }
            fail(v.edge==edge && v.bounds.size==edge.size,"orientation and sized host \(edge)")
            fail(v.tally.done==2 && v.tally.total==3,"visible counter input \(edge)")
            fail(s.contains(panel.frame),"on-screen \(edge)")
            let origin=panel.frame.origin
            desk.start(panel.frame.centerPoint)
            let delta=edge.vertical ? CGPoint(x:3,y:18) : CGPoint(x:18,y:3)
            let moved=CGPoint(x:panel.frame.midX+delta.x,y:panel.frame.midY+delta.y)
            desk.move(moved); desk.finish(moved,true)
            fail(edge.vertical ? abs(panel.frame.minX-origin.x)<0.5 : abs(panel.frame.minY-origin.y)<0.5,"latched to edge \(edge)")
            fail(edge.vertical ? abs(panel.frame.minY-origin.y-18)<0.5 : abs(panel.frame.minX-origin.x-18)<0.5,"moves along edge \(edge)")
            v.layoutSubtreeIfNeeded()
            guard let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(v.bounds.width*2),pixelsHigh:Int(v.bounds.height*2),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0) else { throw NSError(domain:"mini-bitmap",code:2) }
            bitmap.size=v.bounds.size
            v.cacheDisplay(in:v.bounds,to:bitmap)
            let w=bitmap.pixelsWide
            let rangeX=edge.vertical ? 12..<(w-12) : 197..<274
            let rangeY=edge.vertical ? 81..<115 : 19..<47
            var visibleInk=0
            for x in rangeX { for y in rangeY {
                if let c=bitmap.colorAt(x:x,y:y)?.usingColorSpace(.deviceRGB), c.alphaComponent>0.8,c.redComponent<0.50,c.greenComponent<0.48,c.blueComponent<0.40 { visibleInk+=1 }
            }}
            fail(visibleInk>40,"painted digits inside mini badge \(edge), got \(visibleInk) dark pixels")
            if let png=bitmap.representation(using:.png,properties:[:]) {
                try png.write(to:dir.appendingPathComponent(edge.rawValue+".png"))
            }
            desk.start(panel.frame.centerPoint); desk.finish(panel.frame.centerPoint,false)
            fail(desk.look.edge == nil && panel.contentView is NSHostingView<ReceiptFace>,"click expands \(edge)")
            fail(s.contains(panel.frame),"expanded within current screen \(edge)")
            fail(desk.peek?.side == edge,"tap temporarily opens \(edge)")
            let full=panel.frame
            desk.handleOutsidePress(at:full.centerPoint)
            fail(desk.look.edge == nil && panel.frame == full,"clicking on the receipt keeps it open \(edge)")
            let outside=CGPoint(x:full.maxX+42,y:full.midY)
            desk.look.draft=Draft(taskID:nil,date:day,title:"未保存",part:.morning)
            desk.handleOutsidePress(at:outside)
            fail(desk.look.draft?.title=="未保存" && desk.look.edge == nil,"outside click preserves editing \(edge)")
            desk.look.draft=nil
            let originalCenter=desk.peek!.center
            desk.handleOutsidePress(at:outside)
            fail(desk.peek == nil && desk.look.edge == edge,"outside click collapses \(edge)")
            fail(Snap.chip(edge,originalCenter,s)==panel.frame,"same slot after collapse \(edge)")
            fail(desk.ledger.tasks(day).tally.done==2 && desk.ledger.tasks(day).count==3,"unchanged data \(edge)")
            desk.expand()
            desk.handleOutsidePress(at:outside)
            fail(desk.peek == nil && desk.look.edge == nil,"explicitly expanded window stays open \(edge)")
        }
        print("PASS: four chips render, drag, open temporarily, auto-collapse from outside, and preserve drafts and permanent windows")
    }

    static func checkTypography() throws {
        guard let file=Bundle.main.url(forResource:"Yozai",withExtension:"ttf"),
              let name=ReceiptTypography.name,
              let appKit=ReceiptTypography.appKit(13),
              appKit.fontName==name, appKit.pointSize==13 else {
            throw NSError(domain:"Packaged typeface could not be loaded",code:1)
        }
        let face=CTFontCreateWithName(name as CFString,13,nil)
        guard CTFontCopyPostScriptName(face) as String == name,
              let rawSource=CTFontCopyAttribute(face,kCTFontURLAttribute),
              let source=rawSource as? URL,
              source.resolvingSymlinksInPath() == file.resolvingSymlinksInPath() else {
            throw NSError(domain:"Packaged typeface is not the active face",code:2)
        }
        let sample=Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.·/+-% 给猫咪换水整理月照片散步添加待办今日".utf16)
        var glyphs=[CGGlyph](repeating:0,count:sample.count)
        guard CTFontGetGlyphsForCharacters(face,sample,&glyphs,sample.count),
              glyphs.allSatisfy({$0>0}) else { throw NSError(domain:"Mixed sample has missing glyphs",code:3) }
        print("PASS: packaged Yozai, Chinese/Latin/digit glyphs, 13 pt")
    }

    static func checkPaperScroll() throws {
        let sample = FileManager.default.temporaryDirectory.appendingPathComponent("PaperToday-scroll-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: sample) }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let desk = Desk(folder: sample, offscreen: true)
        let day = DeckTestDate(2026,12,11)
        desk.look.date = day
        desk.look.today = day
        for i in 1...18 {
            fail(desk.ledger.save(title: "示例待办 \(i)", part: .morning, id: nil, date: day), "save test row")
        }
        let panel = desk.buildWindow(CGRect(origin: .zero, size: desk.paperSize))
        guard let view = panel.contentView else { throw NSError(domain:"Paper scroll view",code:1) }
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        view.layoutSubtreeIfNeeded()
        func findScroll(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            return view.subviews.lazy.compactMap(findScroll).first
        }
        guard let scroll = findScroll(view), let document = scroll.documentView else {
            throw NSError(domain:"Paper scroll view",code:2)
        }
        fail(document.bounds.height > scroll.contentView.bounds.height + 100, "overflowing task list")
        fail(!scroll.hasVerticalScroller || scroll.verticalScroller?.isHidden == true, "no native vertical scroller")
        let first = scroll.contentView.bounds.origin
        scroll.contentView.scroll(to: CGPoint(x:first.x,y:first.y+120))
        scroll.reflectScrolledClipView(scroll.contentView)
        fail(scroll.contentView.bounds.origin.y > first.y + 80, "list still scrolls")
        print("PASS: overflowing paper list scrolls with no native vertical scroller")
    }

    static func main() {
        do {
            if CommandLine.arguments.contains("--test-paper-scroll") { try checkPaperScroll(); return }
            if CommandLine.arguments.contains("--test-typography") { try checkTypography(); return }
            if CommandLine.arguments.contains("--self-test") { try checks(); return }
            if CommandLine.arguments.count==3 && CommandLine.arguments[1]=="--preview" {
                try preview(CommandLine.arguments[2]); return
            }
            if CommandLine.arguments.count==3 && CommandLine.arguments[1]=="--test-mini" {
                try miniPreview(CommandLine.arguments[2]); return
            }
        } catch { fputs("\(error)\n",stderr); exit(1) }
        let home=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        let desk=Desk(folder:home.appendingPathComponent("PaperToday",isDirectory:true))
        let app=NSApplication.shared
        app.delegate=desk
        withExtendedLifetime(desk) { app.run() }
    }
}

