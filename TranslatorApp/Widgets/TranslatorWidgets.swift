import SwiftUI
import WidgetKit

/// Extensión de widgets: la Live Activity de la conversación y el botón del Centro de Control.
/// Ver docs/MEJORAS.md §8b.
@main
struct TranslatorWidgets: WidgetBundle {
    var body: some Widget {
        TranslationLiveActivity()
        TranslationControl()
    }
}
