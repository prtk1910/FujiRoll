import SwiftUI
import Photos
import ImageIO
import AVKit

let docs = URL.documentsDirectory
let cache = URL.cachesDirectory
struct Shot:Identifiable,Hashable {
 let id:String
 let index:Int32
 var size:UInt32=0
 var type:String {(id as NSString).pathExtension.lowercased()}
 var movie:Bool {type=="mov"}
 var kind:String {movie ? "Movies" : "JPEG"}
 var day:String {
  let d = id.prefix(8)
  guard d.count == 8,d.allSatisfy({$0.isNumber}) else{return "Undated"}
  return "\(d.prefix(4))-\(d.dropFirst(4).prefix(2))-\(d.suffix(2))"
 }
 var url:URL { docs.appendingPathComponent(id) }
 var thumb:URL {cache.appendingPathComponent(id)}
 var label:String {
  let name=String(id.split(separator:"_").dropLast().last ?? "JPEG")
  guard type != "jpg" else{return name}
  return name+" "+type.uppercased()+(size>0 ? " · "+ByteCountFormatter.string(fromByteCount:Int64(size),countStyle:.file) : "")
 }
}
func thumbnail(_ url:URL,_ pixels:Int)->UIImage?{
 if url.pathExtension=="mov" {
  let maker=AVAssetImageGenerator(asset:AVURLAsset(url:url))
  maker.appliesPreferredTrackTransform=true
  maker.maximumSize=CGSize(width:pixels,height:pixels)
  return (try? maker.copyCGImage(at:.zero,actualTime:nil)).map{UIImage(cgImage:$0)}
 }
 guard let src=CGImageSourceCreateWithURL(url as CFURL,nil),let cg=CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:pixels] as CFDictionary) else{return nil}
 return UIImage(cgImage:cg)
}
final class Camera:ObservableObject {
 @Published var shots:[Shot]=[]
 @Published var saved:Set<String>=[]
 @Published var selected:Set<Shot>=[]
 @Published var message="Start Wireless Communication on your Fujifilm camera (X-T10, X-T20 or similar), then join its Wi-Fi in Settings."
 @Published var busy=false
 @Published var scanning=false
 @Published var connected=false
 var canPick:Bool { scanning || (connected && !busy) }
 @Published var day=""
 @Published var kind=""
 @Published var library=false
 let queue=DispatchQueue(label:"FujiRoll.camera")
 private let lock=NSLock()
 private var stopped=false
 func stop(){if scanning {scanning=false;queue.async{self.finish("Stopped.")}};lock.withLock{stopped=true};camera_cancel(1);message="Stopping…"}
 func cancelled()->Bool {lock.withLock{stopped}}
 func start(){lock.withLock{stopped=false};camera_cancel(0);busy=true;UIApplication.shared.isIdleTimerDisabled=true}
 init(){reload()}
 func reload(){saved=Set(((try? FileManager.default.contentsOfDirectory(atPath:docs.path)) ?? []).filter{["jpg","mov"].contains(($0 as NSString).pathExtension)})}
 func finish(_ text:String){
  camera_close()
  DispatchQueue.main.async{self.reload();self.scanning=false;self.busy=false;self.connected=false;self.selected=[];self.shots=[];self.day="";self.kind="";self.message=text;UIApplication.shared.isIdleTimerDisabled=false}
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
   scanning=false;connected=true;busy=false;message="Select files to import."
   return
  }
  queue.async{[self] in
   var name=[CChar](repeating:0,count:160)
   var size:UInt32=0
   let rc=camera_item(i,&name,cache.path,&size)
   let shot=Shot(id:String(cString:name),index:i,size:size)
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
  Task{@MainActor in
   while busy {
    try? await Task.sleep(for:.milliseconds(500))
    let p=camera_progress()
    if busy,p>0,p<100,message.hasPrefix("Importing"){message=(message.components(separatedBy:" · ").first ?? message)+" · \(p)%"}
   }
  }
  queue.async{[self] in
   var n=0
   for shot in batch {
    if cancelled(){break}
    let msg="Importing \(n+1) of \(batch.count)"
    DispatchQueue.main.async{self.message=msg}
    if FileManager.default.fileExists(atPath:shot.url.path){continue}
    let temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+"."+shot.type)
    defer{try? FileManager.default.removeItem(at:temp)}
    let rc=camera_save(shot.index,temp.path)
    if cancelled(){break}
    let complete=shot.type != "jpg" || CGImageSourceCreateWithURL(temp as CFURL,nil).map{CGImageSourceGetStatus($0) == .statusComplete} == true
    guard rc==0,complete else{return finish("Transfer interrupted. \(n) saved. Reconnect and retry.")}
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
    if let preview{Image(uiImage:preview).resizable().scaledToFill()}else{Image(systemName:shot.movie ? "video" : "photo")}
   }.overlay(alignment:.bottomLeading){
    if shot.movie{Image(systemName:"video.fill").font(.caption).foregroundStyle(.white).padding(5).background(.black.opacity(0.5),in:Capsule()).padding(6)}
   }.clipShape(RoundedRectangle(cornerRadius:10))
   Text(shot.label).font(.caption.monospaced())
  }.task(id:shot.id){
   preview=await Task.detached{
    if let data=try? Data(contentsOf:shot.thumb),let image=UIImage(data:data){return image}
    return thumbnail(shot.url,400)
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
      PHAssetCreationRequest.forAsset().addResource(with:shot.movie ? .video : .photo,fileURL:shot.url,options:nil)
     }
     sent.insert(shot.id)
     UserDefaults.standard.set(Array(sent),forKey:"photosExports")
     saved+=1
    }catch{failed+=1}
   }
   status=(stop ? "Stopped. " : "")+"\(saved) saved to Photos."+(failed>0 ? " \(failed) failed. Retry to save the rest." : "")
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
    Button(count==0 ? "Already saved to Photos" : (filtered ? "Save Shown to Photos (\(count))":"Save All to Photos (\(count))")){
     confirm=true
    }.buttonStyle(.borderedProminent).disabled(count==0)
     .confirmationDialog("Save \(count) items?",isPresented:$confirm,titleVisibility:.visible){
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
 var visible:[Shot]{list.filter{(m.day.isEmpty || $0.day==m.day) && (m.kind.isEmpty || $0.kind==m.kind)}}
 var kinds:[String]{Set(list.map{$0.kind}).sorted()}
 var body:some View{
  NavigationStack{
   VStack(alignment:.leading,spacing:12){
    Picker("Source",selection:$m.library){Text("Camera").tag(false);Text("Saved · \(m.saved.count)").tag(true)}.pickerStyle(.segmented).disabled(m.busy || m.connected || exporter.running).onChange(of:m.library){m.day="";m.kind="";m.reload()}
    if !m.library{
     Text(m.message).font(.callout).foregroundStyle(.secondary)
     if m.busy{HStack{ProgressView();Button("Stop"){m.stop()};Spacer()
      if m.scanning{Button("Import \(m.selected.count)"){m.save()}.buttonStyle(.borderedProminent).disabled(m.selected.isEmpty)}
     }}
     else if !m.connected{Button("Browse camera",systemImage:"camera"){m.scan()}.buttonStyle(.borderedProminent)}
     else{HStack{Button("Disconnect"){m.disconnect()};Spacer();Button("Import \(m.selected.count)"){m.save()}.buttonStyle(.borderedProminent).disabled(m.selected.isEmpty)}}
    }
    if !list.isEmpty{
     VStack(alignment:.leading,spacing:8){
      HStack{
      Picker("Date",selection:$m.day){Text("All dates").tag("");ForEach(Set(list.map{$0.day}).sorted(by:>),id:\.self){Text($0).tag($0)}}
      if kinds.count>1{Picker("Type",selection:$m.kind){Text("All types").tag("");ForEach(kinds,id:\.self){Text($0).tag($0)}}}
      }.fixedSize()
      if m.canPick{HStack(spacing:16){
       Button(m.scanning ? "Select shown" : "Select day"){m.selected.formUnion(visible.filter{!m.saved.contains($0.id)})}.disabled(m.day.isEmpty)
       Button("Clear"){m.selected=[]}
      }}
     }.font(.subheadline).disabled(exporter.running)
     if m.library{ExportBar(exporter:exporter,shots:visible,filtered:!m.day.isEmpty || !m.kind.isEmpty)}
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
 @State var image:UIImage?
 @State var player:AVPlayer?
 @State var loaded=false
 var body:some View{
  VStack{
   Text(shot.day)
   Group{
    if let player{VideoPlayer(player:player)}
    else if let image{Image(uiImage:image).resizable().scaledToFit()}
    else if loaded{ContentUnavailableView("No preview",systemImage:"photo",description:Text(shot.label))}
    else{ProgressView()}
   }.task{
    if shot.movie{player=AVPlayer(url:shot.url)}
    else{image=await Task.detached{thumbnail(shot.url,3000)}.value}
    loaded=true
   }.onDisappear{player?.pause()}
   ShareLink(item:shot.url)
   Button(exporter.sent.contains(shot.id) ? "Saved to Photos" : "Save to Photos"){
    exporter.save([shot])
   }.buttonStyle(.borderedProminent).disabled(exporter.running || exporter.sent.contains(shot.id))
   Text(exporter.status)
    }.padding()
 }
}
@main struct Roll:App{var body:some Scene{WindowGroup{Gallery()}}}
