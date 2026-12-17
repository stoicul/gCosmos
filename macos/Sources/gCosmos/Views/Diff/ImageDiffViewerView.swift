import AppKit
import SwiftUI
import gCosmosCore

struct ImageDiffViewerView: View {
    let image: ImageDiffData
    let appearance: EffectiveAppearance

    enum Mode: String, CaseIterable {
        case side = "Side-by-Side"
        case wipe = "Wipe Slider"
        case onion = "Onion-Skin"
    }

    @State private var mode: Mode = .side
    @State private var sliderValue: Double = 0.5

    var body: some View {
        let oldImg = image.oldData.flatMap(NSImage.init(data:))
        let newImg = image.newData.flatMap(NSImage.init(data:))

        VStack(spacing: 0) {
            HStack {
                Text(image.path)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundColor(appearance.textPrimaryColor)
                BadgePill(text: image.mimeType, color: Color(hex: "#A855F7"))
                Spacer()
                CosmosSegmentedPicker(
                    options: Mode.allCases.map { ($0, $0.rawValue) },
                    selection: $mode,
                    appearance: appearance
                )
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(appearance.panelColor)
            .overlay(alignment: .bottom) {
                Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
            }

            ScrollView {
                if mode == .side {
                    HStack(alignment: .top, spacing: 14) {
                        CosmosCard(appearance: appearance) {
                            VStack(spacing: 8) {
                                SectionHeaderLabel(title: "Before (HEAD)", appearance: appearance)
                                if let oldImg {
                                    Image(nsImage: oldImg)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(maxHeight: 380)
                                } else {
                                    Text("New image")
                                        .font(.system(size: 12))
                                        .foregroundColor(appearance.textMutedColor)
                                        .frame(height: 180)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        CosmosCard(appearance: appearance) {
                            VStack(spacing: 8) {
                                SectionHeaderLabel(title: "After (Current)", appearance: appearance)
                                if let newImg {
                                    Image(nsImage: newImg)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(maxHeight: 380)
                                } else {
                                    Text("Deleted image")
                                        .font(.system(size: 12))
                                        .foregroundColor(appearance.textMutedColor)
                                        .frame(height: 180)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(16)
                } else {
                    VStack(spacing: 14) {
                        HStack(spacing: 10) {
                            Text(mode == .wipe ? "Wipe:" : "Opacity:")
                                .font(.system(size: 11.5))
                                .foregroundColor(appearance.textSecondaryColor)
                            Slider(value: $sliderValue, in: 0...1)
                                .frame(width: 280)
                            Text("\(Int(sliderValue * 100))%")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(appearance.textMutedColor)
                        }

                        ZStack {
                            if let oldImg {
                                Image(nsImage: oldImg)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxHeight: 420)
                            }
                            if let newImg {
                                Image(nsImage: newImg)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxHeight: 420)
                                    .opacity(mode == .onion ? sliderValue : 1.0)
                                    .mask(
                                        GeometryReader { geo in
                                            if mode == .wipe {
                                                Rectangle()
                                                    .frame(width: geo.size.width * sliderValue)
                                            } else {
                                                Rectangle()
                                            }
                                        }
                                    )
                            }
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(appearance.panelColor))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(appearance.borderSubtleColor, lineWidth: 1))
                    }
                    .padding(16)
                }
            }
            .background(appearance.obsidianColor)
        }
    }
}
