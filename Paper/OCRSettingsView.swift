import SwiftUI

struct OCRSettingsView: View {
    @ObservedObject var model: OCRSettingsModel
    let save: () -> Void
    let cancel: () -> Void
    @FocusState private var keyHasFocus: Bool

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 5) {
                ForEach(OCRSettingsSection.allCases, id: \.self) { section in
                    Button {
                        keyHasFocus = false
                        model.selectSection(section)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: section.symbol).frame(width: 18)
                            Text(section.title)
                            Spacer(minLength: 0)
                        }
                        .font(.system(size: 14))
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(model.selectedSection == section ? Color.primary.opacity(0.08) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isSaving)
                    .accessibilityIdentifier("ocr.section.\(section.title)")
                }
                Spacer()
            }
            .padding(12)
            .frame(width: 152)
            .frame(maxHeight: .infinity)
            .background(Color(NSColor.windowBackgroundColor))
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 26) {
                    Text(model.selectedSection.title)
                        .font(.system(size: 20, weight: .semibold))
                    if model.selectedSection == .api { apiPane }
                    else { formatPane }
                    Spacer(minLength: 0)
                }
                .padding(28)
                .disabled(model.isSaving)
                Divider()
                HStack(spacing: 10) {
                    if model.isSaving { ProgressView().controlSize(.small).accessibilityLabel("正在保存") }
                    Spacer()
                    Button("取消", action: cancel)
                        .keyboardShortcut(.cancelAction)
                        .disabled(model.isSaving)
                    Button("保存", action: save)
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.isSaving || model.isLoadingKey)
                        .accessibilityIdentifier("ocr.save")
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(NSColor.controlBackgroundColor))
        }
        .frame(minWidth: 680, minHeight: 400)
        .alert("OCR API", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            if model.selectedSection == .api, !model.canEditKey {
                Button("重试") { model.retryKeyLoad() }
            }
            Button("确定") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }

    private var apiPane: some View {
        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 22) {
            GridRow {
                Text("OCR 提供商").frame(width: 94, alignment: .leading)
                Picker("OCR 提供商", selection: Binding(get: { model.configuration.provider }, set: {
                    keyHasFocus = false
                    model.selectProvider($0)
                })) {
                    ForEach(OCRProvider.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 210, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("ocr.provider")
            }
            GridRow {
                Text("API key").frame(width: 94, alignment: .leading)
                HStack(spacing: 8) {
                    Group {
                        if model.revealsKey { TextField("API key", text: $model.apiKey) }
                        else { SecureField("API key", text: $model.apiKey) }
                    }
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .focused($keyHasFocus)
                    .onSubmit(save)
                    .disabled(!model.canEditKey)
                    .accessibilityIdentifier("ocr.apiKey")
                    if model.isLoadingKey {
                        ProgressView().controlSize(.small).frame(width: 22, height: 22)
                    } else {
                        Button {
                            model.revealsKey.toggle()
                            keyHasFocus = true
                        } label: {
                            Image(systemName: model.revealsKey ? "eye.slash" : "eye").frame(width: 22, height: 22)
                        }
                        .buttonStyle(.plain)
                        .help(model.revealsKey ? "隐藏 API key" : "显示 API key")
                        .disabled(!model.canEditKey)
                    }
                }
            }
            if model.configuration.provider == .simpletex {
                GridRow {
                    Text("识别内容").frame(width: 94, alignment: .leading)
                    Picker("识别内容", selection: Binding(get: { model.configuration.recognitionMode },
                        set: { model.selectRecognitionMode($0) })) {
                        ForEach(OCRRecognitionMode.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 210, alignment: .leading)
                    .accessibilityIdentifier("ocr.mode")
                }
                GridRow {
                    Color.clear.frame(width: 94, height: 1)
                    Link(destination: URL(string: "https://simpletex.cn/user/center")!) {
                        Label("SimpleTeX 开发平台", systemImage: "arrow.up.right")
                    }
                    .font(.system(size: 12))
                }
            }
        }
        .font(.system(size: 14))
    }

    private var formatPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("公式定界符").font(.system(size: 14, weight: .medium))
            Picker("公式定界符", selection: Binding(get: { model.configuration.formulaFormat }, set: { model.selectFormat($0) })) {
                ForEach(OCRFormulaFormat.allCases) { format in
                    Text(format.title).font(.system(size: 14, design: format == .bare ? .default : .monospaced)).tag(format)
                }
            }
            .labelsHidden()
            .pickerStyle(.radioGroup)
            .accessibilityIdentifier("ocr.formulaFormat")
        }
    }
}
