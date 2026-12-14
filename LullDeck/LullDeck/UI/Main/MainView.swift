import SwiftUI

/// The main window: sidebar, the current page, and the Now Playing bar underneath.
struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var navigator = model.navigator
        VStack(spacing: 0) {
            if navigator.showsNowPlaying {
                NowPlayingView()
            } else {
                NavigationSplitView {
                    SidebarView()
                } detail: {
                    NavigationStack(path: $navigator.path) {
                        root
                            .navigationDestination(for: Route.self) { RouteView(route: $0) }
                    }
                    .safeAreaInset(edge: .top, spacing: 0) { StatusBanner() }
                }
            }
            NowPlayingBar()
        }
        .frame(minWidth: 920, minHeight: 580)
        .sheet(item: Bindable(model).newPlaylistRequest) { request in
            PlaylistDetailsSheet(mode: .create(uris: request.uris))
        }
        .onKeyPress(.space) {
            // Text fields handle Space themselves; this only sees it when focus is elsewhere.
            guard model.engine.status == .ready else { return .ignored }
            togglePlayPause(model)
            return .handled
        }
    }

    @ViewBuilder
    private var root: some View {
        switch model.navigator.sidebar ?? .search {
        case .search: SearchView()
        case .queue: QueueView()
        case .likedSongs: LikedSongsView()
        case .savedAlbums: SavedAlbumsView()
        case .followedArtists: FollowedArtistsView()
        case .playlist(let id): PlaylistView(id: id).id(id)
        }
    }
}

/// Problems worth interrupting for: signed out, Soloist not running, a failed action.
struct StatusBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            if !model.isSignedIn {
                banner("Your Spotify sign-in has expired.", action: "Sign In") { model.signIn() }
            }
            switch model.engine.status {
            case .ready, .starting:
                EmptyView()
            case .notPaired:
                banner("Soloist isn't paired. Pair it again in Settings › Player.", action: nil) {}
            case .expired:
                banner("Your Soloist build has expired. Download a newer one, then choose it in Settings › Player.",
                       action: "Download") { NSWorkspace.shared.open(SoloistBuild.downloadPage) }
            default:
                banner("Soloist: \(model.engine.status.summary)", action: "Start") {
                    Task { await model.engine.start() }
                }
            }
            if let error = model.actionError {
                banner(error, action: "Dismiss") { model.dismissActionError() }
                    .task(id: error) {
                        try? await Task.sleep(for: .seconds(6))
                        model.dismissActionError()
                    }
            }
        }
    }

    private func banner(_ text: String, action: String?, perform: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: "exclamationmark.circle").foregroundStyle(SkinColor.accent)
            Text(text).lineLimit(2)
            Spacer()
            if let action { Button(action, action: perform) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(SkinColor.accent.opacity(0.12))
    }
}
