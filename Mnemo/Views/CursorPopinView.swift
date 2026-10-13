import SwiftUI

/// Content of the popin opened at the pointer: the same clipboard list as the edge panel, in a smaller glass card.
struct CursorPopinView: View {
    @EnvironmentObject private var state: CursorPopinState

    private static let host = PanelHost(
        width: CursorPopinController.size.width,
        close: { CursorPopinController.shared.close() },
        paste: { AutoPaste.paste { CursorPopinController.shared.close(completion: $0) } }
    )

    var body: some View {
        ZStack {
            // The transparent margin belongs to the window, so a click there has to dismiss by hand.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { CursorPopinController.shared.close() }
            if state.isOpen {
                ClipPanelContent(host: Self.host)
                    .frame(width: CursorPopinController.size.width, height: CursorPopinController.size.height)
                    .panelGlass(in: RoundedRectangle(cornerRadius: 20))
                    .scaleEffect(state.isPresented ? 1 : 0.94, anchor: state.anchor)
                    .opacity(state.isPresented ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeOut(duration: CursorPopinController.fadeDuration), value: state.isPresented)
    }
}
