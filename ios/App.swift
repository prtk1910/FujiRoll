import SwiftUI
import Photos
import ImageIO

let docs = URL.documentsDirectory
let cache = URL.cachesDirectory
struct Shot:Identifiable,Hashable {
 let id:String
 let index:Int32
 var day:String {
  let d = id.prefix(8)
  guard d.count == 8,d.allSatisfy({$0.isNumber}) else{return "Undated"}
  return "\(d.prefix(4))-\(d.dropFirst(4).prefix(2))-\(d.suffix(2))"
 }
 var url:URL { docs.appendingPathComponent(id) }
 var thumb:URL {cache.appendingPathComponent(id)}
 var label:String {String(id.split(separator:"_").dropLast().last ?? "JPEG")}
}
final class Camera:ObservableObject {
 @Published var shots:[Shot]=[]
 @Published var saved:Set<String>=[]
 @Published var selected:Set<Shot>=[]
 @Published var message="Start Wireless Communication on your X-T10, then join its Wi-Fi in Settings."
 @Published var busy=false
 @Published var scanning=false
 @Published var connected=false
 var canPick:Bool { scanning || (connected && !busy) }
 @Published var day=""
 @Published var library=false
 let queue=DispatchQueue(label:"FujiRoll.camera")
 private let lock=NSLock()
 private var stopped=false
 func stop(){if scanning {scanning=false;queue.async{self.finish("Stopped.")}};lock.withLock{stopped=true};message="Stopping after the current file…"}
 func cancelled()->Bool {lock.withLock{stopped}}
 func start(){lock.withLock{stopped=false};busy=true;UIApplication.shared.isIdleTimerDisabled=true}
 init(){reload()}
 func reload(){saved=Set(((try? FileManager.default.contentsOfDirectory(atPath:docs.path)) ?? []).filter{$0.hasSuffix(".jpg")})}
 func finish(_ text:String){
  camera_close()
  DispatchQueue.main.async{self.reload();self.scanning=false;self.busy=false;self.connected=false;self.selected=[];self.shots=[];self.day="";self.message=text;UIApplication.shared.isIdleTimerDisabled=false}
 }
 func scan(){
  guard !busy && !connected else{return}
  start();scanning=true;message="Allow Local Network and approve FujiRoll on the camera."
  queue.async{[self] in
   let count=camera_open()
   DispatchQueue.main.async{
    guard self.scanning else{return}
    if count>0 {self.next(0,count)}
    else {self.scanning=false;self.queue.async{self.finish(count==0 ? "No images available." : "Connection failed. Rejoin the camera Wi-Fi and retry.")}}
   }
  }
 }
 // Schedule only one camera read at a time. Import can take over between reads.
 private func next(_ i:Int32,_ count:Int32){
  guard scanning else{return}
  if i==count {
   scanning=false;connected=true;busy=false;message="Select JPEGs to import."
   return
  }
  queue.async{[self] in
   var name=[CChar](repeating:0,count:160)
   let rc=camera_item(i,&name,cache.path)
   let shot=Shot(id:String(cString:name),index:i)
   DispatchQueue.main.async{
    guard self.scanning else{return}
    if rc<0 {
     self.scanning=false
     self.queue.async{self.finish("Camera disconnected. Restart Wireless Communication.")}
     return
    }
    if rc==1{self.shots.append(shot)}
    self.message="Browsing \(i+1) of \(count)"
    self.next(i+1,count)
   }
  }
 }
 func disconnect(){busy=true;queue.async{self.finish("Disconnected.")}}
 func save(){
  guard canPick && !selected.isEmpty else{return}
  scanning=false;message="Starting import…"
  let batch=selected.sorted{$0.index<$1.index}
  start()
  queue.async{[self] in
   var n=0
   for shot in batch {
    if cancelled(){break}
    let msg="Importing \(n+1) of \(batch.count)"
    DispatchQueue.main.async{self.message=msg}
    if FileManager.default.fileExists(atPath:shot.url.path){continue}
    let temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer{try? FileManager.default.removeItem(at:temp)}
    guard camera_save(shot.index,temp.path)==0,let src=CGImageSourceCreateWithURL(temp as CFURL,nil),CGImageSourceGetStatus(src) == .statusComplete else{return finish("Transfer interrupted. \(n) saved. Reconnect and retry.")}
    do{try FileManager.default.moveItem(at:temp,to:shot.url);n+=1}
    catch{return finish(error.localizedDescription)}
   }
   finish("\(n) saved in Files → On My iPhone → Fuji Roll.")
  }
 }
}
struct Tile:View{
 let shot:Shot
 @State var preview:UIImage?
 var body:some View{
  VStack{
   Color.secondary.opacity(0.12).aspectRatio(1.4,contentMode:.fit).overlay{
    if let preview{Image(uiImage:preview).resizable().scaledToFill()}else{Image(systemName:"photo")}
   }.clipShape(RoundedRectangle(cornerRadius:10))
   Text(shot.label).font(.caption.monospaced())
  }.task(id:shot.id){
   preview=await Task.detached{
    if let image=UIImage(contentsOfFile:shot.thumb.path){return image}
    guard let src=CGImageSourceCreateWithURL(shot.url as CFURL,nil),let cg=CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:400] as CFDictionary) else{return UIImage?.none}
    return UIImage(cgImage:cg)
   }.value
  }
 }
}
@MainActor final class Exporter:ObservableObject {
 @Published var sent=Set(UserDefaults.standard.stringArray(forKey:"photosExports") ?? [])
 @Published var running=false
 @Published var status=""
 @Published var stop=false
 func pending(_ shots:[Shot])->[Shot]{ shots.filter{!sent.contains($0.id)} }
 func save(_ shots:[Shot]){
  guard !running else{return}
  let batch=pending(shots)
  guard !batch.isEmpty else{return}
  running=true;stop=false;status="Checking Photos access…"
  Task {
   defer{running=false}
   guard await PHPhotoLibrary.requestAuthorization(for:.addOnly) == .authorized else{
    status="Allow Fuji Roll to add photos in Settings.";return
   }
   var saved=0,failed=0
   for (i,shot) in batch.enumerated(){
    if stop{break}
    status="Saving \(i+1) of \(batch.count)…"
    guard FileManager.default.fileExists(atPath:shot.url.path) else{failed+=1;continue}
    do{
     try await PHPhotoLibrary.shared().performChanges {
      PHAssetCreationRequest.forAsset().addResource(with:.photo,fileURL:shot.url,options:nil)
     }
     sent.insert(shot.id)
     UserDefaults.standard.set(Array(sent),forKey:"photosExports")
     saved+=1
    }catch{failed+=1}
   }
   status=(stop ? "Stopped. " : "")+"\(saved) saved to Photos."+(failed>0 ? " \(failed) failed. Retry to save remaining photos." : "")
  }
 }
}
struct ExportBar:View {
 @ObservedObject var exporter:Exporter
 let shots:[Shot]
 let filtered:Bool
 @State private var confirm=false
 var body:some View{
  let count=exporter.pending(shots).count
  VStack(alignment:.leading,spacing:6){
   if exporter.running {
    HStack{ProgressView();Button("Stop"){exporter.stop=true}.disabled(exporter.stop)}
   }else{
    Button(count==0 ? "Already saved to Photos" : (filtered ? "Save Day to Photos (\(count))":"Save All to Photos (\(count))")){
     confirm=true
    }.buttonStyle(.borderedProminent).disabled(count==0)
     .confirmationDialog("Save \(count) photos?",isPresented:$confirm,titleVisibility:.visible){
      Button("Save to Photos"){exporter.save(shots)}
      Button("Cancel",role:.cancel){}
     }message:{Text("Copies saved before version 1.2 or outside Fuji Roll may be duplicated. Originals stay in Fuji Roll.")}
   }
   if !exporter.status.isEmpty{Text(exporter.status).font(.footnote).foregroundStyle(.secondary)}
  }
 }
}
struct Gallery:View{
 @StateObject var exporter=Exporter()
 @StateObject var m=Camera()
 @State var detail:Shot?
 var list:[Shot]{m.library ? m.saved.sorted(by:>).map{Shot(id:$0,index:-1)} : m.shots}
 var visible:[Shot]{list.filter{m.day.isEmpty || $0.day==m.day}}
 var body:some View{
  NavigationStack{
   VStack(alignment:.leading,spacing:12){
    Picker("Source",selection:$m.library){Text("Camera").tag(false);Text("Saved · \(m.saved.count)").tag(true)}.pickerStyle(.segmented).disabled(m.busy || m.connected || exporter.running).onChange(of:m.library){m.day="";m.reload()}
    if !m.library{
     Text(m.message).font(.callout).foregroundStyle(.secondary)
     if m.busy{HStack{ProgressView();Button("Stop"){m.stop()};Spacer()
      if m.scanning{Button("Import \(m.selected.count)"){m.save()}.buttonStyle(.borderedProminent).disabled(m.selected.isEmpty)}
     }}
     else if !m.connected{Button("Browse JPEGs",systemImage:"camera"){m.scan()}.buttonStyle(.borderedProminent)}
     else{HStack{Button("Disconnect"){m.disconnect()};Spacer();Button("Import \(m.selected.count)"){m.save()}.buttonStyle(.borderedProminent).disabled(m.selected.isEmpty)}}
    }
    if !list.isEmpty{
     HStack{
      Picker("Date",selection:$m.day){Text("All dates").tag("");ForEach(Set(list.map{$0.day}).sorted(by:>),id:\.self){Text($0).tag($0)}}
      Spacer()
      if m.canPick{
       Button(m.scanning ? "Select shown" : "Select day"){m.selected.formUnion(visible.filter{!m.saved.contains($0.id)})}.disabled(m.day.isEmpty)
       Button("Clear"){m.selected=[]}
      }
     }.font(.subheadline).disabled(exporter.running)
     if m.library{ExportBar(exporter:exporter,shots:visible,filtered:!m.day.isEmpty)}
    }
    ScrollView{
     LazyVGrid(columns:[GridItem(.adaptive(minimum:140))],spacing:16){
      ForEach(visible){s in
       Button{
        if m.library{detail=s}
        else if m.selected.contains(s){m.selected.remove(s)}else{m.selected.insert(s)}
       }label:{
        Tile(shot:s).overlay(alignment:.topTrailing){
         if !m.library{Image(systemName:m.saved.contains(s.id) ? "checkmark.seal.fill" : m.selected.contains(s) ? "checkmark.circle.fill":"circle").font(.title2).foregroundStyle(.white).background(.black.opacity(0.5),in:Circle()).padding(6)}
        }
       }.disabled(exporter.running || (!m.library && (m.saved.contains(s.id) || !m.canPick)))
      }
     }
    }
   }.padding().navigationTitle("Fuji Roll").sheet(item:$detail){s in Detail(shot:s,exporter:exporter)}
  }.tint(.teal)
 }
}
struct Detail:View{
 let shot:Shot
 @ObservedObject var exporter:Exporter
 var body:some View{
  VStack{
   Text(shot.day)
   if let image=UIImage(contentsOfFile:shot.url.path){Image(uiImage:image).resizable().scaledToFit()}
   ShareLink(item:shot.url)
   Button(exporter.sent.contains(shot.id) ? "Saved to Photos" : "Save to Photos"){
    exporter.save([shot])
   }.buttonStyle(.borderedProminent).disabled(exporter.running || exporter.sent.contains(shot.id))
   Text(exporter.status)
    }.padding()
 }
}
@main struct Roll:App{var body:some Scene{WindowGroup{Gallery()}}}
