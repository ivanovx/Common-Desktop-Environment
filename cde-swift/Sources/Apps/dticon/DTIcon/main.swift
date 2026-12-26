import Foundation
import CX11
import CCairo
import MotifX11
import Glibc

private enum Tool: String, CaseIterable { case pencil="Pencil", line="Line", rectangle="Rectangle", ellipse="Ellipse", fill="Flood fill", erase="Eraser", picker="Pick color", select="Select", paste="Paste", hotspot="Hot spot", polyline="Polyline", polygon="Polygon" }
private enum PromptAction { case open, save, resize, color }

private final class App {
    let display: OpaquePointer
    let window: Window
    let visual: UnsafeMutablePointer<Visual>
    let screen: Int32
    var surface: OpaquePointer?
    var context: OpaquePointer?
    var width=960, height=680
    var doc=IconDocument()
    var undo:[IconDocument]=[]
    var currentURL:URL?
    var tool:Tool = .pencil
    var color=RGBA(r:30,g:90,b:190,a:255)
    var dragStart:(Int,Int)?
    var selection:(Int,Int,Int,Int)?
    var clipboard:IconFragment?
    var pathPoints:[(Int,Int)] = []
    var cursor:(Int,Int)?
    var promptAction:PromptAction = .save
    var filledShapes=false
    var gridEnabled=true
    var prompt:String?
    var promptValue=""
    var message="Ready — SVG, XPM/PM, XBM/BM"
    var iconCache=[String:[UInt32]]()
    var running=true
    let iconsPath:String

    init?() {
        guard let d=XOpenDisplay(nil) else { return nil }; display=d
        screen=XDefaultScreen(d)
        guard let defaultVisual = XDefaultVisual(d,screen) else { XCloseDisplay(d); return nil }
        visual=defaultVisual
        DisplayScale.configure(d)
        let root=XRootWindow(d,screen); let newWindow=XCreateSimpleWindow(d,root,70,50,UInt32(DisplayScale.physical(960)),UInt32(DisplayScale.physical(680)),1,
              UInt(XBlackPixel(d,screen)),UInt(XWhitePixel(d,screen))); window=newWindow
        let title="dticon-swift — CDE Icon Editor"
        _ = title.withCString { XStoreName(d,newWindow,$0) }
        XSelectInput(d,window,ExposureMask | StructureNotifyMask | ButtonPressMask | ButtonReleaseMask | PointerMotionMask | KeyPressMask)
        XMapWindow(d,window)
        let env=ProcessInfo.processInfo.environment
        let exe=URL(fileURLWithPath:CommandLine.arguments[0]).standardizedFileURL
        let candidates=[env["DTICON_ICON_DIR"], env["CDE_CONFIGURATION_TOP"].map{"\($0)/appconfig/icons/C"}, env["CDE_DATA_TOP"].map{"\($0)/appconfig/icons/C"}, env["CDE_INSTALLATION_TOP"].map{"\($0)/appconfig/icons/C"}, "/usr/dt/appconfig/icons/C", "/usr/local/dt/appconfig/icons/C", exe.deletingLastPathComponent().appendingPathComponent("../share/appconfig/icons/C").standardizedFileURL.path, FileManager.default.currentDirectoryPath+"/icons"].compactMap{$0}
        iconsPath=candidates.first(where:{FileManager.default.fileExists(atPath:$0)}) ?? ""
        if !iconsPath.isEmpty { message="Global SVG icons: \(iconsPath)" }
    }
    private static func scaledContext(_ surface:OpaquePointer)->OpaquePointer? {
        cairo_surface_set_device_scale(surface,Double(DisplayScale.factor),Double(DisplayScale.factor))
        return cairo_create(surface)
    }
    func run() {
        // Drawing and events are in logical pixels.
        guard let xSurface = cairo_xlib_surface_create(display,window,visual,Int32(DisplayScale.physical(width)),Int32(DisplayScale.physical(height))),
              let cairoContext = Self.scaledContext(xSurface) else {
            XDestroyWindow(display,window); XCloseDisplay(display); return
        }
        surface=xSurface; context=cairoContext
        while running { var e=XEvent(); XNextEvent(display,&e); DisplayScale.toLogical(&e)
            switch e.type {
            case Expose: draw()
            case ConfigureNotify: width=max(500,Int(e.xconfigure.width)); height=max(400,Int(e.xconfigure.height)); cairo_xlib_surface_set_size(xSurface,Int32(DisplayScale.physical(width)),Int32(DisplayScale.physical(height))); draw()
            case ButtonPress: handleButton(e.xbutton)
            case MotionNotify:
                if !pathPoints.isEmpty, let point=canvasPoint(Int(e.xmotion.x),Int(e.xmotion.y)) { cursor=point; draw() }
            case ButtonRelease: finishStroke(e.xbutton)
            case KeyPress: handleKey(e.xkey)
            default: break
            }
        }
        cairo_destroy(cairoContext); cairo_surface_destroy(xSurface); XDestroyWindow(display,window); XCloseDisplay(display)
    }
    var c:OpaquePointer { context! }
    func rgba(_ p:RGBA) { cairo_set_source_rgba(c,Double(p.r)/255,Double(p.g)/255,Double(p.b)/255,Double(p.a)/255) }
    func rect(_ x:Double,_ y:Double,_ w:Double,_ h:Double,_ p:RGBA) { rgba(p); cairo_rectangle(c,x,y,w,h); cairo_fill(c) }
    func text(_ s:String,_ x:Double,_ y:Double,_ p:RGBA=RGBA(r:25,g:30,b:35,a:255), size:Double=13) { rgba(p); cairo_select_font_face(c,"Sans",CAIRO_FONT_SLANT_NORMAL,CAIRO_FONT_WEIGHT_NORMAL); cairo_set_font_size(c,size); s.withCString{cairo_move_to(c,x,y); cairo_show_text(c,$0)} }
    func draw() {
        rect(0,0,Double(width),Double(height),RGBA(r:224,g:225,b:227,a:255))
        rect(0,0,Double(width),36,RGBA(r:198,g:199,b:202,a:255)); text("File     Edit     View     Image     Help",12,23,size:14)
        rect(0,36,Double(width),48,RGBA(r:210,g:211,b:213,a:255))
        let actions=[("document-new-symbolic.svg","New"),("document-open-symbolic.svg","Open"),("document-save-symbolic.svg","Save"),("document-save-as-symbolic.svg","Save As"),("edit-undo-symbolic.svg","Undo"),("edit-cut-symbolic.svg","Cut"),("edit-copy-symbolic.svg","Copy"),("edit-paste-symbolic.svg","Paste"),("object-rotate-right-symbolic.svg","Rotate"),("object-flip-horizontal-symbolic.svg","Flip H"),("object-flip-vertical-symbolic.svg","Flip V"),("zoom-fit-best-symbolic.svg","Resize"),("view-grid-symbolic.svg","Grid"),("view-grid-symbolic.svg","Fill")]
        for (i,item) in actions.enumerated(){ let x=6+i*66; rect(Double(x),42,63,36,RGBA(r:226,g:227,b:229,a:255)); drawSVG(item.0,x+2,47,21); text(item.1,Double(x+25),64,size:9) }
        let left=Double(width-180); rect(left,84,180,Double(height-120),RGBA(r:206,g:207,b:209,a:255)); text("Tools",left+12,105,size:13)
        for (i,t) in Tool.allCases.enumerated(){ let y=110+i*27; rect(left+8,Double(y),164,23,t == tool ? RGBA(r:178,g:203,b:233,a:255):RGBA(r:222,g:223,b:225,a:255)); text(t.rawValue,left+18,Double(y+16),size:10) }
        text("Color",left+12,465,size:13); for i in 0..<8 { let p=palette(i); rect(left+12+Double((i%4)*36),Double(475+(i/4)*30),28,24,p); if color==p { rgba(RGBA(r:20,g:20,b:20,a:255)); cairo_set_line_width(c,2); cairo_rectangle(c,left+12+Double((i%4)*36),Double(475+(i/4)*30),28,24); cairo_stroke(c) } }
        rect(left+12,540,146,26,RGBA(r:222,g:223,b:225,a:255)); text("Custom color…",left+22,558,size:11)
        let scale=max(2,min(12,min(Int((Double(height-150)/Double(doc.height)).rounded(.down)),Int((Double(width-230)/Double(doc.width)).rounded(.down)))))
        let canvasW=doc.width*scale, canvasH=doc.height*scale, ox=max(15,(width-180-canvasW)/2), oy=max(95,(height-36-canvasH)/2)
        rect(Double(ox-1),Double(oy-1),Double(canvasW+2),Double(canvasH+2),RGBA(r:90,g:91,b:94,a:255))
        for y in 0..<doc.height { for x in 0..<doc.width { let p=doc[x,y]; if p.a==0 { let shade=((x/8+y/8)%2)==0 ? 240.0:218.0; rect(Double(ox+x*scale),Double(oy+y*scale),Double(scale),Double(scale),RGBA(r:UInt8(shade),g:UInt8(shade),b:UInt8(shade),a:255)) } else { rect(Double(ox+x*scale),Double(oy+y*scale),Double(scale),Double(scale),p) } } }
        if gridEnabled && scale>=6 { rgba(RGBA(r:130,g:132,b:135,a:130)); cairo_set_line_width(c,0.5); for x in 0...doc.width { cairo_move_to(c,Double(ox+x*scale),Double(oy)); cairo_line_to(c,Double(ox+x*scale),Double(oy+canvasH)) }; for y in 0...doc.height { cairo_move_to(c,Double(ox),Double(oy+y*scale)); cairo_line_to(c,Double(ox+canvasW),Double(oy+y*scale)) }; cairo_stroke(c) }
        if let (sx,sy,sw,sh)=selection { rgba(RGBA(r:30,g:75,b:130,a:255)); cairo_set_line_width(c,2); cairo_rectangle(c,Double(ox+sx*scale),Double(oy+sy*scale),Double(sw*scale),Double(sh*scale)); cairo_stroke(c) }
        if !pathPoints.isEmpty { rgba(color); cairo_set_line_width(c,Double(max(1,scale))); cairo_set_line_cap(c,CAIRO_LINE_CAP_ROUND); cairo_move_to(c,Double(ox+pathPoints[0].0*scale+scale/2),Double(oy+pathPoints[0].1*scale+scale/2)); for p in pathPoints.dropFirst(){cairo_line_to(c,Double(ox+p.0*scale+scale/2),Double(oy+p.1*scale+scale/2))}; if let cursor { cairo_line_to(c,Double(ox+cursor.0*scale+scale/2),Double(oy+cursor.1*scale+scale/2)) }; cairo_stroke(c) }
        if let hotspot=doc.hotSpot { rgba(RGBA(r:220,g:30,b:30,a:255)); cairo_set_line_width(c,1); let hx=Double(ox+hotspot.0*scale),hy=Double(oy+hotspot.1*scale); cairo_move_to(c,hx-5,hy);cairo_line_to(c,hx+5,hy);cairo_move_to(c,hx,hy-5);cairo_line_to(c,hx,hy+5);cairo_stroke(c) }
        if let prompt { rect(0,Double(height-64),Double(width-180),64,RGBA(r:242,g:239,b:220,a:255)); text(prompt+promptValue,12,Double(height-38),size:13) }
        rect(0,Double(height-36),Double(width),36,RGBA(r:190,g:191,b:194,a:255)); text("\(doc.width) × \(doc.height) px     \(currentURL?.lastPathComponent ?? "Untitled")     \(message)",12,Double(height-13),size:11)
        if let surface { cairo_surface_flush(surface) }
    }
    func drawSVG(_ name:String,_ x:Int,_ y:Int,_ size:Int) {
        guard !iconsPath.isEmpty,let path=findIcon(name) else { text("◆",Double(x+4),Double(y+19)); return }
        let pixelSize=DisplayScale.physical(size); var px=iconCache[path]; if px == nil { var b=[UInt32](repeating:0,count:pixelSize*pixelSize); let ok=path.withCString{ file in b.withUnsafeMutableBufferPointer{buffer in dticon_svg_render(file,Int32(pixelSize),Int32(pixelSize),buffer.baseAddress,buffer.count)} }; if ok != 0 {px=b;iconCache[path]=b} }
        guard let pixels=px else{return}
        pixels.withUnsafeBytes { raw in
            guard let data=raw.baseAddress?.assumingMemoryBound(to: UInt8.self),
                  let surf=cairo_image_surface_create_for_data(UnsafeMutablePointer(mutating:data),CAIRO_FORMAT_ARGB32,Int32(pixelSize),Int32(pixelSize),Int32(pixelSize*4)) else{return}
            cairo_surface_set_device_scale(surf,Double(DisplayScale.factor),Double(DisplayScale.factor))
            cairo_set_source_surface(c,surf,Double(x),Double(y)); cairo_paint(c); cairo_surface_destroy(surf)
        }
    }
    func findIcon(_ name:String)->String? { let fm=FileManager.default; for dir in (try? fm.contentsOfDirectory(atPath:iconsPath)) ?? [] { let p="\(iconsPath)/\(dir)/\(name)"; if fm.fileExists(atPath:p){return p} }; let p="\(iconsPath)/\(name)"; return fm.fileExists(atPath:p) ? p:nil }
    func palette(_ i:Int)->RGBA { [RGBA(r:30,g:90,b:190,a:255),RGBA(r:200,g:40,b:40,a:255),RGBA(r:40,g:150,b:60,a:255),RGBA(r:245,g:190,b:30,a:255),RGBA(r:40,g:40,b:40,a:255),RGBA(r:255,g:255,b:255,a:255),RGBA(r:150,g:65,b:170,a:255),RGBA.clear][i] }
    func canvasPoint(_ px:Int,_ py:Int)->(Int,Int)? { let scale=max(2,min(12,min(Int((Double(height-150)/Double(doc.height)).rounded(.down)),Int((Double(width-230)/Double(doc.width)).rounded(.down))))); let ox=max(15,(width-180-doc.width*scale)/2), oy=max(95,(height-36-doc.height*scale)/2); let x=(px-ox)/scale,y=(py-oy)/scale; return px>=ox && py>=oy && x<doc.width && y<doc.height ? (x,y):nil }
    func handleButton(_ e:XButtonEvent) {
        let x=Int(e.x), y=Int(e.y)
        if y>=42 && y<80 {
            let index=(x-6)/66
            switch index {
            case 0: newDoc()
            case 1: ask("Open path: ", action: .open)
            case 2: save()
            case 3: ask("Save as: ", action: .save)
            case 4: undoDoc()
            case 5: copySelection(cut: true)
            case 6: copySelection(cut: false)
            case 7: tool = .paste; message = clipboard == nil ? "Select an area and copy it first" : "Click in the canvas to paste"
            case 8: checkpoint(); doc.rotateClockwise(); selection = nil
            case 9: checkpoint(); doc.flipHorizontally(); selection = nil
            case 10: checkpoint(); doc.flipVertically(); selection = nil
            case 11: ask("New size (width,height): ", action: .resize)
            case 12: gridEnabled.toggle()
            case 13: filledShapes.toggle(); message=filledShapes ? "Filled shapes enabled" : "Outline shapes enabled"
            default: break
            }
            draw(); return
        }
        let side=width-180
        if x>=side && y>=110 && y<461 { let i=(y-110)/27; if i<Tool.allCases.count {tool=Tool.allCases[i];pathPoints=[];cursor=nil;draw()};return }
        if x>=side+12 && x<side+156 && y>=475 && y<529 { let cx=(x-side-12)/36,cy=(y-475)/30;let i=cy*4+cx;if i<8{color=palette(i);draw()};return }
        if x>=side+12 && x<side+160 && y>=540 && y<568 { ask("Color (#RRGGBB): ",action:.color);draw();return }
        guard let p=canvasPoint(x,y) else{return}; if prompt != nil{return}
        if tool == .polygon || tool == .polyline {
            if e.button == 3 { finishPath(); return }
            pathPoints.append(p);cursor=p;draw();return
        }
        switch tool {
        case .picker: let picked=doc[p.0,p.1]; if picked.a>0 { color=picked }; draw()
        case .fill: checkpoint(); doc.fill(p.0,p.1,with:color); draw()
        case .hotspot: checkpoint(); doc.hotSpot=p; draw()
        case .paste:
            if let clipboard { checkpoint(); doc.paste(clipboard,at:p.0, y:p.1); message="Pasted selection"; draw() }
        default: dragStart=p; draw()
        }
    }
    func finishStroke(_ e:XButtonEvent) {
        guard let a=dragStart, let b=canvasPoint(Int(e.x),Int(e.y)) else { dragStart=nil; return }
        switch tool {
        case .select:
            let left=min(a.0,b.0), top=min(a.1,b.1)
            selection=(left,top,abs(b.0-a.0)+1,abs(b.1-a.1)+1)
        case .pencil, .erase, .line, .rectangle, .ellipse:
            checkpoint()
            switch tool {
            case .pencil, .erase: doc.line(a.0,a.1,b.0,b.1,color:tool == .erase ? .clear:color)
            case .line: doc.line(a.0,a.1,b.0,b.1,color:color)
            case .rectangle: doc.shape(a,b,color:color,ellipse:false,filled:filledShapes)
            case .ellipse: doc.shape(a,b,color:color,ellipse:true,filled:filledShapes)
            default: break
            }
        default: break
        }
        dragStart=nil; draw()
    }
    func finishPath(){
        guard pathPoints.count >= 2 else { pathPoints=[];cursor=nil;draw();return }
        checkpoint()
        if tool == .polygon { doc.polygon(pathPoints,color:color,filled:filledShapes) }
        else { for i in 1..<pathPoints.count { let a=pathPoints[i-1],b=pathPoints[i];doc.line(a.0,a.1,b.0,b.1,color:color) } }
        pathPoints=[];cursor=nil;draw()
    }
    func handleKey(_ event:XKeyEvent) { var e=event; var buf=[CChar](repeating:0,count:64);var keysym:KeySym=0;let n=buf.withUnsafeMutableBufferPointer{XLookupString(&e,$0.baseAddress,Int32($0.count-1),&keysym,nil)};buf[min(max(0,Int(n)),buf.count-1)]=0;let ch=n>0 ? String(cString:buf):""
        if prompt != nil {
            if keysym==XK_Return { let value=promptValue, action=promptAction; prompt=nil; promptValue=""; applyPrompt(value, action: action) }
            else if keysym==XK_Escape {prompt=nil;promptValue=""}
            else if keysym==XK_BackSpace {if !promptValue.isEmpty{promptValue.removeLast()}}
            else if !ch.isEmpty {promptValue += ch}
            draw();return
        }
        let controlDown = (e.state & UInt32(ControlMask)) != 0
        if controlDown && (keysym==XK_o || keysym==XK_O) {ask("Open path: ",action:.open)}
        else if controlDown && (keysym==XK_s || keysym==XK_S) {currentURL == nil ? ask("Save as: ",action:.save):save()}
        else if controlDown && (keysym==XK_n || keysym==XK_N) {newDoc()}
        else if controlDown && (keysym==XK_z || keysym==XK_Z) {undoDoc()}
        else if controlDown && (keysym==XK_c || keysym==XK_C) {copySelection(cut:false)}
        else if controlDown && (keysym==XK_x || keysym==XK_X) {copySelection(cut:true)}
        else if controlDown && (keysym==XK_v || keysym==XK_V) {tool = .paste; message="Click in the canvas to paste"}
        else if keysym==XK_Escape {running=false};draw()
    }
    func ask(_ s:String,action:PromptAction){prompt=s;promptValue="";promptAction=action;message=s}
    func applyPrompt(_ value:String,action:PromptAction){
        switch action {
        case .open: if !value.isEmpty { open(value) }
        case .save: if !value.isEmpty { save(URL(fileURLWithPath:value)) }
        case .resize:
            let parts=value.split(whereSeparator:{ $0=="," || $0=="x" || $0=="X" || $0.isWhitespace }).compactMap{Int($0)}
            if parts.count>=2 { checkpoint();doc.resize(width:parts[0],height:parts[1]);selection=nil;message="Resized icon" }
            else { message="Enter width,height (1–512)" }
        case .color:
            let hex=value.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:"#",with:"")
            if hex.count==6,let rgb=UInt32(hex,radix:16) { color=RGBA(r:UInt8(rgb>>16),g:UInt8((rgb>>8)&255),b:UInt8(rgb&255),a:255);message="Selected #\(hex.uppercased())" }
            else { message="Enter a color as #RRGGBB" }
        }
    }
    func copySelection(cut:Bool){
        guard let (x,y,w,h)=selection else { message="Select an area first"; return }
        clipboard=doc.extract(x:x,y:y,width:w,height:h)
        if cut { checkpoint(); for py in y..<min(doc.height,y+h) { for px in x..<min(doc.width,x+w) { doc[px,py] = .clear } };selection=nil;message="Cut selection" }
        else { message="Copied selection" }
        draw()
    }
    func checkpoint(){undo.append(doc);if undo.count>30{undo.removeFirst()}}
    func undoDoc(){guard let d=undo.popLast() else{return};doc=d}
    func newDoc(){checkpoint();doc=IconDocument();currentURL=nil;selection=nil;message="New icon"}
    func open(_ path:String){do{doc=try IconDocument.load(URL(fileURLWithPath:path));currentURL=URL(fileURLWithPath:path);message="Opened"}catch{message="Could not open: \(error.localizedDescription)"}}
    func save(_ url:URL?=nil){let target=url ?? currentURL;guard let target else{ask("Save as: ",action:.save);return};do{try doc.save(target);currentURL=target;message="Saved \(target.lastPathComponent)"}catch{message="Could not save: \(error.localizedDescription)"}}
}

guard let app=App() else { fputs("dticon-swift: cannot open X display\n",stderr); exit(1) }
// "-f file", as the C dticon: open the icon to edit (Create Action uses it).
if let index=CommandLine.arguments.firstIndex(of:"-f"), index+1<CommandLine.arguments.count { app.open(CommandLine.arguments[index+1]) }
app.run()
