import Foundation

enum AppLanguage: String, CaseIterable {
    case en = "en"
    case pt = "pt"
    case zh = "zh"
    case es = "es"

    var displayName: String {
        switch self {
        case .en: return "English"
        case .pt: return "Português"
        case .zh: return "简体中文"
        case .es: return "Español"
        }
    }

    static var current: AppLanguage {
        get {
            if let raw = UserDefaults.standard.string(forKey: "SoraShotLanguage"),
               let lang = AppLanguage(rawValue: raw) {
                return lang
            }
            let preferred = Locale.preferredLanguages.first ?? "en"
            if preferred.hasPrefix("pt") { return .pt }
            if preferred.hasPrefix("zh") { return .zh }
            if preferred.hasPrefix("es") { return .es }
            return .en
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "SoraShotLanguage")
            NotificationCenter.default.post(name: .soraShotLanguageChanged, object: nil)
        }
    }
}

extension Notification.Name {
    static let soraShotLanguageChanged = Notification.Name("SoraShotLanguageChanged")
}

enum L10n {
    private static func t(_ en: String, pt: String, zh: String, es: String) -> String {
        switch AppLanguage.current {
        case .en: return en
        case .pt: return pt
        case .zh: return zh
        case .es: return es
        }
    }

    // Menu bar
    static var captureArea: String { t("Capture Area", pt: "Capturar Área", zh: "区域截图", es: "Capturar Área") }
    static var ocrArea: String { t("OCR Text / Table", pt: "OCR Texto / Tabela", zh: "OCR 文字 / 表格识别", es: "OCR Texto / Tabla") }
    static var longScreenshot: String { t("Long Screenshot", pt: "Captura Longa", zh: "长截图", es: "Captura Larga") }
    static var pinClipboard: String { t("Pin Clipboard Image", pt: "Fixar Imagem da Área de Transferência", zh: "贴图（剪贴板）", es: "Fijar Imagen del Portapapeles") }
    static var quickCapture: String { t("Quick Capture (Save Screen)", pt: "Captura Rápida (Guardar Ecrã)", zh: "快速截屏（保存屏幕）", es: "Captura Rápida (Guardar Pantalla)") }
    static var hideShowPins: String { t("Hide / Show All Pins", pt: "Ocultar / Mostrar Fixações", zh: "隐藏 / 显示所有贴图", es: "Ocultar / Mostrar Fijaciones") }
    static var closeAllPins: String { t("Close All Pins", pt: "Fechar Todas as Fixações", zh: "关闭所有贴图", es: "Cerrar Todas las Fijaciones") }
    static var f1ShortcutToggle: String { t("Use F1 for Quick Capture", pt: "Usar F1 para Captura Rápida", zh: "启用 F1 快捷截图", es: "Usar F1 para Captura Rápida") }
    static var launchAtLogin: String { t("Launch at Login", pt: "Iniciar com o macOS", zh: "开机自启", es: "Iniciar al iniciar sesión") }
    static var languageMenu: String { t("Language", pt: "Idioma", zh: "语言", es: "Idioma") }
    static var settingsMenu: String { t("Settings...", pt: "Definições...", zh: "设置...", es: "Ajustes...") }
    static var settingsTitle: String { t("SoraShot Settings", pt: "Definições do SoraShot", zh: "SoraShot 设置", es: "Ajustes de SoraShot") }
    static var shortcutsSection: String { t("Keyboard Shortcuts (click to change)", pt: "Atalhos de Teclado (clique para alterar)", zh: "快捷键（点击修改）", es: "Atajos de Teclado (clic para cambiar)") }
    static var pressShortcut: String { t("Press shortcut...", pt: "Pressione as teclas...", zh: "请按下快捷键...", es: "Pulsa las teclas...") }
    static var resetDefaults: String { t("Reset Defaults", pt: "Repor Padrões", zh: "恢复默认", es: "Restaurar") }
    static var permissionsSection: String { t("macOS Permissions", pt: "Permissões do macOS", zh: "macOS 权限", es: "Permisos de macOS") }
    static var screenRecordingPerm: String { t("Screen Recording", pt: "Gravação de Tela", zh: "屏幕录制", es: "Grabación de Pantalla") }
    static var accessibilityPerm: String { t("Accessibility (Auto-Scroll)", pt: "Acessibilidade (Rolagem Auto)", zh: "辅助功能（自动滚动）", es: "Accesibilidad (Auto-Scroll)") }
    static var grantedStatus: String { t("Granted", pt: "Permitido", zh: "已授权", es: "Permitido") }
    static var notGrantedStatus: String { t("Not Granted", pt: "Não Permitido", zh: "未授权", es: "No Permitido") }
    static var openPrivacyPane: String { t("Open", pt: "Abrir", zh: "打开", es: "Abrir") }
    static var launchAtLoginHint: String { t("No Ads • Zero Tracking • Native", pt: "Sem Anúncios • Zero Rastreamento • Nativo", zh: "无广告 • 零追踪 • 原生极速", es: "Sin Anuncios • Cero Rastreo • Nativo") }
    static var quit: String { t("Quit SoraShot", pt: "Sair do SoraShot", zh: "退出 SoraShot", es: "Salir de SoraShot") }

    // Toolbar & Annotations
    static var toolRect: String { t("Rectangle", pt: "Retângulo", zh: "矩形", es: "Rectángulo") }
    static var toolCircle: String { t("Circle", pt: "Círculo", zh: "圆形", es: "Círculo") }
    static var toolArrow: String { t("Arrow", pt: "Seta", zh: "箭头", es: "Flecha") }
    static var toolBrush: String { t("Brush", pt: "Pincel", zh: "画笔", es: "Pincel") }
    static var toolText: String { t("Text", pt: "Texto", zh: "文字", es: "Texto") }
    static var toolStep: String { t("Step Number", pt: "Número", zh: "序号", es: "Número") }
    static var toolMosaic: String { t("Mosaic", pt: "Mosaico", zh: "马赛克", es: "Mosaico") }
    static var toolBlur: String { t("Blur", pt: "Desfoque", zh: "模糊", es: "Desenfoque") }
    static var undo: String { t("Undo", pt: "Desfazer", zh: "撤销", es: "Deshacer") }
    static var redo: String { t("Redo", pt: "Refazer", zh: "重做", es: "Rehacer") }
    static var ocr: String { t("OCR", pt: "OCR", zh: "文字识别", es: "OCR") }
    static var pin: String { t("Pin", pt: "Fixar", zh: "贴图", es: "Fijar") }
    static var save: String { t("Save", pt: "Salvar", zh: "保存", es: "Guardar") }
    static var saveFormatLabel: String { t("Format:", pt: "Formato:", zh: "格式:", es: "Formato:") }
    static var defaultFormatLabel: String { t("Default Format", pt: "Formato Padrão", zh: "默认格式", es: "Formato Predeterminado") }
    static var captureStyleLabel: String { t("Capture Style", pt: "Estilo de Captura", zh: "截图样式", es: "Estilo de Captura") }
    static var captureStyleMacOS: String { t("macOS Style (⌘⇧4)", pt: "Estilo macOS (⌘⇧4)", zh: "macOS 样式 (⌘⇧4)", es: "Estilo macOS (⌘⇧4)") }
    static var captureStyleMagnifier: String { t("Pixel Magnifier", pt: "Lupa de Píxeis", zh: "像素放大镜", es: "Lupa de Píxeles") }
    static var copy: String { t("Copy", pt: "Copiar", zh: "复制", es: "Copiar") }
    static var cancel: String { t("Cancel", pt: "Cancelar", zh: "取消", es: "Cancelar") }

    // Overlay hints
    static var copyColorHint: String { t("C: Copy Hex", pt: "C: Copiar Hex", zh: "C: 复制色值", es: "C: Copiar Hex") }

    // Pin window
    static var copyImage: String { t("Copy Image", pt: "Copiar Imagem", zh: "复制图片", es: "Copiar Imagen") }
    static var saveImage: String { t("Save Image...", pt: "Salvar Imagem...", zh: "保存图片...", es: "Guardar Imagen...") }
    static var extractTextOCR: String { t("Extract Text (OCR)", pt: "Extrair Texto (OCR)", zh: "识别文字 (OCR)", es: "Extraer Texto (OCR)") }
    static var resetZoom: String { t("Reset Zoom (100%)", pt: "Redefinir Zoom (100%)", zh: "重置缩放 (100%)", es: "Restablecer zoom (100%)") }
    static var opacity: String { t("Opacity", pt: "Opacidade", zh: "透明度", es: "Opacidad") }
    static var closePin: String { t("Close", pt: "Fechar", zh: "关闭", es: "Cerrar") }

    // OCR Window
    static var ocrResultTitle: String { t("OCR Result", pt: "Resultado do OCR", zh: "OCR 识别结果", es: "Resultado OCR") }
    static var copyText: String { t("Copy Text", pt: "Copiar Texto", zh: "复制文本", es: "Copiar Texto") }
    static var copyMarkdownTable: String { t("Copy Markdown Table", pt: "Copiar Tabela Markdown", zh: "复制 Markdown 表格", es: "Copiar Tabla Markdown") }
    static var copyTSV: String { t("Copy Table (TSV)", pt: "Copiar Tabela (TSV)", zh: "复制表格 (TSV)", es: "Copiar Tabla (TSV)") }
    static var noTextFound: String { t("No text detected in the selected region.", pt: "Nenhum texto detectado na região selecionada.", zh: "未在所选区域检测到文字。", es: "No se detectó texto en el área seleccionada.") }
    static var tableDetectedBadge: String { t("Table Detected", pt: "Tabela Detectada", zh: "已识别为表格", es: "Tabla Detectada") }
    static var copiedToast: String { t("Copied!", pt: "Copiado!", zh: "已复制!", es: "¡Copiado!") }

    // Long screenshot
    static var autoScroll: String { t("Auto Scroll", pt: "Rolagem Automática", zh: "自动滚动", es: "Desplazamiento Automático") }
    static var stopScroll: String { t("Pause", pt: "Pausar", zh: "暂停", es: "Pausar") }
    static var finishStitch: String { t("Finish & Open", pt: "Finalizar", zh: "完成拼接", es: "Finalizar") }
    static var framesLabel: String { t("Frames", pt: "Quadros", zh: "帧数", es: "Cuadros") }
    static var manualScrollHint: String { t("Scroll the page manually or click Auto Scroll", pt: "Role a página manualmente ou clique em Rolagem Automática", zh: "手动滚动页面或点击自动滚动", es: "Desplaza manualmente o pulsa Desplazamiento Automático") }

    // Permissions
    static var permissionsWindowTitle: String { t("SoraShot Permissions", pt: "Permissões do SoraShot", zh: "SoraShot 权限", es: "Permisos de SoraShot") }
    static var permissionsWindowSubtitle: String { t("Grant the permissions below so SoraShot can capture, detect UI elements, and auto-scroll.", pt: "Conceda as permissões abaixo para o SoraShot capturar, detetar elementos e fazer rolagem automática.", zh: "请授予以下权限，以便 SoraShot 正常截图、识别控件和自动滚动。", es: "Concede los siguientes permisos para capturar, detectar controles y desplazarse automáticamente.") }
    static var screenRecordingDesc: String { t("Needed to capture screens, run OCR, and stitch long screenshots.", pt: "Necessário para capturar ecrãs, executar OCR e capturas longas.", zh: "用于截取屏幕、文字识别和长截图。", es: "Necesario para capturar pantallas, OCR y capturas largas.") }
    static var accessibilityDesc: String { t("Needed to detect window UI elements and auto-scroll.", pt: "Necessário para detetar elementos de janela e rolagem automática.", zh: "用于识别窗口控件和自动滚动。", es: "Necesario para detectar controles de ventana y desplazamiento automático.") }
    static var allowButton: String { t("Allow…", pt: "Permitir…", zh: "授权…", es: "Permitir…") }
    static var dragToAllowHint: String { t("Drag SoraShot into System Settings and enable it", pt: "Arraste o SoraShot para os Ajustes do Sistema e ative-o", zh: "将 SoraShot 拖入系统设置列表并启用", es: "Arrastra SoraShot a Ajustes del Sistema y actívalo") }
    static var relaunchToApply: String { t("Screen Recording granted — restarting SoraShot…", pt: "Gravação de Tela permitida — a reiniciar o SoraShot…", zh: "已授予录屏权限 — 正在重启 SoraShot…", es: "Permiso concedido — reiniciando SoraShot…") }
    static var editPin: String { t("Edit Pin", pt: "Editar Fixação", zh: "编辑贴图", es: "Editar Fijación") }
    static var quickCaptureSaved: String { t("Screenshot Saved", pt: "Captura Guardada", zh: "截图已保存", es: "Captura Guardada") }
    static var revealInFinder: String { t("Click to show in Finder", pt: "Clique para mostrar no Finder", zh: "点击在访达中显示", es: "Clic para mostrar en Finder") }

    // Feedback & conflicts
    static var hotkeyConflictWarning: String { t("Shortcut unavailable (in use)", pt: "Atalho indisponível (em uso)", zh: "快捷键不可用（已被占用）", es: "Atajo no disponible (en uso)") }
    static var modifierRequiredHint: String { t("Include ⌘, ⌃, ⌥, or ⇧", pt: "Inclua ⌘, ⌃, ⌥ ou ⇧", zh: "请配合 ⌘/⌃/⌥/⇧ 使用", es: "Incluye ⌘, ⌃, ⌥ o ⇧") }
    static var duplicateShortcutHint: String { t("Shortcut already assigned", pt: "Atalho já atribuído", zh: "快捷键已被占用", es: "Atajo ya asignado") }

    // Main menu & alerts
    static var editMenu: String { t("Edit", pt: "Editar", zh: "编辑", es: "Edición") }
    static var cut: String { t("Cut", pt: "Cortar", zh: "剪切", es: "Cortar") }
    static var paste: String { t("Paste", pt: "Colar", zh: "粘贴", es: "Pegar") }
    static var selectAll: String { t("Select All", pt: "Selecionar Tudo", zh: "全选", es: "Seleccionar todo") }
    static var windowMenu: String { t("Window", pt: "Janela", zh: "窗口", es: "Ventana") }
    static var launchAtLoginErrorTitle: String { t("Could Not Update Launch at Login", pt: "Não Foi Possível Atualizar o Início Automático", zh: "无法更改开机自启设置", es: "No se pudo actualizar el inicio automático") }
    static var launchAtLoginApprovalHint: String { t("Approval Required", pt: "Aprovação Necessária", zh: "需要系统批准", es: "Requiere aprobación") }

    // Updates
    static var checkForUpdates: String { t("Check for Updates…", pt: "Procurar Atualizações…", zh: "检查更新…", es: "Buscar actualizaciones…") }
    static var updateAvailableTitle: String { t("Update Available", pt: "Atualização Disponível", zh: "发现新版本", es: "Actualización disponible") }
    static func updateAvailableMessage(new: String, current: String) -> String {
        t(
            "A new version of SoraShot (\(new)) is available. You are currently using \(current).",
            pt: "Está disponível uma nova versão do SoraShot (\(new)). Está a usar a versão \(current).",
            zh: "SoraShot 新版本 (\(new)) 已发布，当前版本为 \(current)。",
            es: "Hay una nueva versión de SoraShot (\(new)) disponible. Estás usando la \(current)."
        )
    }
    static var upToDateTitle: String { t("You're Up to Date", pt: "SoraShot Atualizado", zh: "已是最新版本", es: "Estás al día") }
    static func upToDateMessage(current: String) -> String {
        t(
            "SoraShot \(current) is currently the newest version available.",
            pt: "O SoraShot \(current) já é a versão mais recente.",
            zh: "SoraShot \(current) 已是最新版本。",
            es: "SoraShot \(current) ya es la versión más reciente."
        )
    }
    static var updateCheckFailedTitle: String { t("Update Check Failed", pt: "Falha ao Procurar Atualizações", zh: "检查更新失败", es: "Error al buscar actualizaciones") }
    static var downloadUpdate: String { t("Download Update", pt: "Transferir Atualização", zh: "前往下载", es: "Descargar actualización") }
    static var later: String { t("Later", pt: "Mais Tarde", zh: "稍后", es: "Más tarde") }
    static var skipVersion: String { t("Skip This Version", pt: "Ignorar Esta Versão", zh: "跳过此版本", es: "Omitir esta versión") }
}
