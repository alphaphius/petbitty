import AppKit
import SwiftUI

/// Shows only the artwork supplied by the connected player; never substitutes another album.
struct MediaArtworkView: View {
    var data: Data?
    var body: some View {
        Group {
            if let data, let image = NSImage(data:data) {
                Image(nsImage:image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors:[Color.orange.opacity(0.16),Color.orange.opacity(0.05)],startPoint:.topLeading,endPoint:.bottomTrailing)
                    Image(systemName:"music.note").font(.system(size:38,weight:.medium)).foregroundStyle(.orange.opacity(0.65))
                }
            }
        }.frame(width:112,height:112)
            .clipShape(RoundedRectangle(cornerRadius:15))
            .overlay(RoundedRectangle(cornerRadius:15).stroke(.orange.opacity(0.12)))
            .accessibilityLabel(data == nil ? "Album artwork unavailable" : "Current album artwork")
    }
}

struct DashboardMediaView: View {
    @ObservedObject var store: CompanionStore
    private let cocoa = Color(red:0.29,green:0.19,blue:0.16)
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Label("Your soundtrack",systemImage:"music.note.list").font(.system(size:19,weight:.bold,design:.rounded))
            if let media = store.playingMedia {
                VStack(alignment:.center,spacing:17) {
                    MediaArtworkView(data:media.artworkData)
                    VStack(alignment:.center,spacing:7) {
                        HStack(spacing:6) {
                            Image(systemName:media.source == "Music" ? "music.note" : "play.circle.fill")
                                .foregroundStyle(media.source == "Music" ? Color.pink : Color.green)
                            Text(media.source).font(.system(size:12,weight:.semibold))
                            Text(media.isPlaying ? "Playing" : "Paused").font(.system(size:10)).foregroundStyle(.secondary)
                        }
                        Text(media.title).font(.system(size:17,weight:.bold,design:.rounded)).lineLimit(2).help(media.title)
                        if !media.artist.isEmpty { Text(media.artist).font(.system(size:12)).foregroundStyle(.secondary).lineLimit(1).help(media.artist) }
                        HStack(spacing:19) {
                            transport("Previous track",icon:"backward.end.fill",player:media.source,command:.previous)
                            Button { store.mediaCommand(media.source,.playPause) } label: {
                                Image(systemName:media.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size:17,weight:.semibold)).foregroundStyle(.white)
                                    .frame(width:40,height:40).background(.orange,in:Circle())
                            }.buttonStyle(.plain).help(media.isPlaying ? "Pause" : "Play").accessibilityLabel(media.isPlaying ? "Pause" : "Play")
                            transport("Next track",icon:"forward.end.fill",player:media.source,command:.next)
                        }.padding(.top,3).disabled(store.mediaControlBusy)
                    }
                }.padding(16).frame(maxWidth:.infinity,alignment:.center)
                    .background(.white.opacity(0.76),in:RoundedRectangle(cornerRadius:21))
                    .overlay(RoundedRectangle(cornerRadius:21).stroke(.orange.opacity(0.18)))
            } else {
                VStack(spacing:12) {
                    MediaArtworkView(data:nil)
                    Text("A little music for your day").font(.system(size:17,weight:.bold,design:.rounded))
                    Text("Play a track in a connected Music or Spotify app.").font(.system(size:12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.frame(maxWidth:.infinity).padding(.vertical,18)
            }
            ForEach(["Music","Spotify"],id:\.self) { player in
                if store.mediaEnabled(player) && store.playingMedia?.source != player {
                    HStack {
                        Label(player,systemImage:"music.note").font(.system(size:12,weight:.semibold))
                        Spacer()
                        Button("Play / Pause") { store.mediaCommand(player,.playPause) }.buttonStyle(.bordered)
                    }.disabled(store.mediaControlBusy)
                }
            }
            if !store.data.musicEnabled && store.data.spotifyEnabled != true {
                Text("Enable Music or Spotify in Settings → Connections.").font(.system(size:11)).foregroundStyle(.secondary)
            }
            if !store.mediaControlStatus.isEmpty { Text(store.mediaControlStatus).font(.caption).foregroundStyle(.secondary) }
        }.foregroundStyle(cocoa).padding(6)
    }
    private func transport(_ label:String,icon:String,player:String,command:MediaCommand) -> some View {
        Button { store.mediaCommand(player,command) } label: { Image(systemName:icon).font(.system(size:17,weight:.semibold)).frame(width:24,height:32) }
            .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}
