import Foundation
struct Row:Decodable {let t:Double;let hands:[[[Double]]]}
@main struct Scan {
 static func main() throws {
 for file in CommandLine.arguments.dropFirst(){
 let rows=try Data(contentsOf:URL(fileURLWithPath:file)).split(separator:10).map{try JSONDecoder().decode(Row.self,from:Data($0))}
 let samples=rows.map{r in (r.t,r.hands.map{$0.map{$0[2]<0.32 ? nil : CGPoint(x:$0[0],y:$0[1])}})}
 for i in samples.indices {
 let t=samples[i].0
 if file.hasSuffix("right") ? !(5.8...11.8).contains(t) : t>1.9 {continue}
 var e=Express(canvas:true),pan=CanvasPan(),good=0,bad=0
 for (time,h) in samples[i...] {
 if time>(file.hasSuffix("right") ? 12.6 : 3.0) {break}
 for a in e.read(h,time:time){
 if case .begin = a {pan=CanvasPan()}
 if case .move(let p)=a {let x=Int(pan.delta(p,time:time).x)*(file.hasSuffix("right") ? 1 : -1);good+=max(0,x);bad+=max(0,-x)}
 }
 }
 print(URL(fileURLWithPath:file).lastPathComponent,i,t,good,bad)
 }
 }
 }
}
