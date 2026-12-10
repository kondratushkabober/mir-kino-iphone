import UIKit

final class MainViewController: UIViewController {
    private let work = DispatchQueue(label: "ru.mirkino.installer.iphone.work")
    private let gate = NSLock()
    private var busy = false
    private var phoneIp = ""
    private var selected = ""

    private let ipValue = UILabel()
    private let ipNote = UILabel()
    private let statusLabel = UILabel()
    private let logView = UITextView()
    private let manualField = UITextField()
    private let tvStack = UIStackView()
    private let copyButton = UIButton(type: .system)
    private let scanButton = UIButton(type: .system)
    private let manualButton = UIButton(type: .system)
    private let checkButton = UIButton(type: .system)
    private let installButton = UIButton(type: .system)
    private let removeButton = UIButton(type: .system)

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Palette.bg
        build()
        reloadIp()
        refreshButtons()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if !isBusy { reloadIp() }
    }

    private func build() {
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        view.addSubview(scroll)
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: 20, left: 20, bottom: 32, right: 20)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
        ])

        let header = UIStackView()
        header.axis = .horizontal
        header.spacing = 12
        header.alignment = .center
        let logo = UIImageView(image: UIImage(named: "logo"))
        logo.contentMode = .scaleAspectFit
        logo.translatesAutoresizingMaskIntoConstraints = false
        logo.widthAnchor.constraint(equalToConstant: 64).isActive = true
        logo.heightAnchor.constraint(equalToConstant: 64).isActive = true
        let titles = UIStackView()
        titles.axis = .vertical
        titles.spacing = 2
        let title = UILabel()
        title.text = "Мир Кино Samsung"
        title.textColor = Palette.text
        title.font = .systemFont(ofSize: 22, weight: .bold)
        let subtitle = UILabel()
        subtitle.text = "Установщик"
        subtitle.textColor = Palette.muted
        subtitle.font = .systemFont(ofSize: 14, weight: .regular)
        titles.addArrangedSubview(title)
        titles.addArrangedSubview(subtitle)
        header.addArrangedSubview(logo)
        header.addArrangedSubview(titles)
        stack.addArrangedSubview(header)

        let ipCaption = label("Локальный адрес телефона", size: 14, color: Palette.muted, bold: false)
        stack.addArrangedSubview(ipCaption)
        ipValue.text = "определяем…"
        ipValue.textColor = Palette.gold
        ipValue.font = .systemFont(ofSize: 32, weight: .bold)
        ipValue.adjustsFontSizeToFitWidth = true
        ipValue.minimumScaleFactor = 0.6
        stack.addArrangedSubview(ipValue)
        ipNote.text = "Этот адрес вписывают в Host PC IP на телевизоре."
        ipNote.textColor = Palette.muted
        ipNote.font = .systemFont(ofSize: 14)
        ipNote.numberOfLines = 0
        stack.addArrangedSubview(ipNote)
        styleGhost(copyButton, "Скопировать адрес")
        copyButton.addTarget(self, action: #selector(copyIp), for: .touchUpInside)
        stack.addArrangedSubview(copyButton)

        stack.addArrangedSubview(label("Как включить установку", size: 18, color: Palette.text, bold: true))
        let steps = label("1. Телефон и телевизор в одном Wi-Fi.\n2. На пульте откройте Apps и наберите 12345.\n3. Включите Developer Mode.\n4. В Host PC IP впишите адрес телефона выше. Это не адрес телевизора.\n5. Нажмите OK и перезагрузите телевизор.\n6. Вернитесь сюда, найдите телевизор и нажмите «Установить».", size: 15, color: Palette.log, bold: false)
        stack.addArrangedSubview(steps)

        stack.addArrangedSubview(label("Телевизор", size: 18, color: Palette.text, bold: true))
        styleGhost(scanButton, "Найти телевизор")
        scanButton.addTarget(self, action: #selector(scanTapped), for: .touchUpInside)
        stack.addArrangedSubview(scanButton)
        stack.addArrangedSubview(label("Ищем Samsung в режиме разработчика в этой сети Wi-Fi.", size: 14, color: Palette.muted, bold: false))
        statusLabel.textColor = Palette.text
        statusLabel.font = .systemFont(ofSize: 15)
        statusLabel.numberOfLines = 0
        stack.addArrangedSubview(statusLabel)

        tvStack.axis = .vertical
        tvStack.spacing = 8
        stack.addArrangedSubview(tvStack)

        manualField.placeholder = "192.168.0.20"
        manualField.keyboardType = .numbersAndPunctuation
        manualField.autocorrectionType = .no
        manualField.autocapitalizationType = .none
        manualField.textColor = Palette.text
        manualField.backgroundColor = Palette.card
        manualField.layer.cornerRadius = 12
        manualField.layer.borderWidth = 1
        manualField.layer.borderColor = Palette.gold.cgColor
        manualField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 44))
        manualField.leftViewMode = .always
        manualField.heightAnchor.constraint(equalToConstant: 48).isActive = true
        manualField.attributedPlaceholder = NSAttributedString(string: "192.168.0.20", attributes: [.foregroundColor: Palette.muted])
        stack.addArrangedSubview(manualField)
        styleGhost(manualButton, "Выбрать этот адрес")
        manualButton.addTarget(self, action: #selector(useManual), for: .touchUpInside)
        stack.addArrangedSubview(manualButton)

        styleGhost(checkButton, "Проверить телевизор")
        checkButton.addTarget(self, action: #selector(checkTapped), for: .touchUpInside)
        stack.addArrangedSubview(checkButton)
        styleFilled(installButton, "Установить Мир Кино")
        installButton.addTarget(self, action: #selector(installTapped), for: .touchUpInside)
        stack.addArrangedSubview(installButton)
        styleGhost(removeButton, "Удалить Мир Кино")
        removeButton.addTarget(self, action: #selector(removeTapped), for: .touchUpInside)
        stack.addArrangedSubview(removeButton)

        logView.isEditable = false
        logView.isSelectable = true
        logView.backgroundColor = .clear
        logView.textColor = Palette.log
        logView.font = .systemFont(ofSize: 14)
        logView.textContainerInset = .zero
        logView.textContainer.lineFragmentPadding = 0
        logView.heightAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true
        stack.addArrangedSubview(logView)
    }

    private func label(_ text: String, size: CGFloat, color: UIColor, bold: Bool) -> UILabel {
        let view = UILabel()
        view.text = text
        view.textColor = color
        view.font = .systemFont(ofSize: size, weight: bold ? .bold : .regular)
        view.numberOfLines = 0
        return view
    }

    private func styleGhost(_ button: UIButton, _ title: String) {
        button.setTitle(title, for: .normal)
        button.setTitleColor(Palette.gold, for: .normal)
        button.setTitleColor(Palette.muted, for: .disabled)
        button.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold)
        button.backgroundColor = .clear
        button.layer.cornerRadius = 12
        button.layer.borderWidth = 1
        button.layer.borderColor = Palette.gold.cgColor
        button.contentEdgeInsets = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
    }

    private func styleFilled(_ button: UIButton, _ title: String) {
        button.setTitle(title, for: .normal)
        button.setTitleColor(Palette.ink, for: .normal)
        button.setTitleColor(Palette.ink, for: .disabled)
        button.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold)
        button.backgroundColor = Palette.gold
        button.layer.cornerRadius = 12
        button.contentEdgeInsets = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
    }

    private var isBusy: Bool {
        gate.lock()
        defer { gate.unlock() }
        return busy
    }

    private func tryStart() -> Bool {
        gate.lock()
        defer { gate.unlock() }
        if busy { return false }
        busy = true
        return true
    }

    private func endWork() {
        gate.lock()
        busy = false
        gate.unlock()
        DispatchQueue.main.async { self.refreshButtons() }
    }

    private func reloadIp() {
        phoneIp = Lan.localIpv4() ?? ""
        if phoneIp.isEmpty {
            ipValue.text = "не найден"
            ipNote.text = "Подключите телефон к Wi-Fi телевизора и откройте приложение снова."
        } else {
            ipValue.text = phoneIp
            if Lan.rank(phoneIp) < 1 {
                ipNote.text = "Это не адрес домашней сети. Подключите телефон к Wi-Fi телевизора."
            } else {
                ipNote.text = "Этот адрес вписывают в Host PC IP на телевизоре."
            }
        }
        refreshButtons()
    }

    private func refreshButtons() {
        let on = isBusy
        UIApplication.shared.isIdleTimerDisabled = on
        scanButton.isEnabled = !on
        manualButton.isEnabled = !on
        copyButton.isEnabled = !on && !phoneIp.isEmpty
        let ready = !selected.isEmpty && !on
        installButton.isEnabled = ready
        checkButton.isEnabled = ready
        removeButton.isEnabled = ready
        installButton.alpha = ready ? 1 : 0.45
    }

    private func showTvs(_ ips: [String]) {
        var unique = [String]()
        for ip in ips where !unique.contains(ip) { unique.append(ip) }
        if unique.count == 1 { selected = unique[0] }
        for view in tvStack.arrangedSubviews {
            tvStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for ip in unique {
            let button = UIButton(type: .system)
            let picked = ip == selected
            button.setTitle(picked ? "Выбран \(ip)" : ip, for: .normal)
            button.setTitleColor(picked ? Palette.ink : Palette.gold, for: .normal)
            button.backgroundColor = picked ? Palette.gold : .clear
            button.contentHorizontalAlignment = .left
            button.titleLabel?.font = .systemFont(ofSize: 17, weight: .bold)
            button.contentEdgeInsets = UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
            button.layer.cornerRadius = 12
            button.accessibilityIdentifier = ip
            button.addTarget(self, action: #selector(pickTv(_:)), for: .touchUpInside)
            tvStack.addArrangedSubview(button)
        }
        refreshButtons()
    }

    private func line(_ text: String) {
        DispatchQueue.main.async {
            let prev = self.logView.text ?? ""
            let key = text.split(separator: " ").first.map(String.init) ?? ""
            let progress = key == "Скачано" || key == "Передано"
            if progress && !prev.isEmpty {
                let parts = prev.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                if let last = parts.last, last.hasPrefix(key) {
                    var next = parts
                    next[next.count - 1] = text
                    self.logView.text = next.joined(separator: "\n")
                    return
                }
            }
            if prev.isEmpty { self.logView.text = text }
            else if !prev.hasSuffix(text) { self.logView.text = prev + "\n" + text }
        }
    }

    private func runDevice(_ block: @escaping (String) throws -> Void) {
        let tv = selected
        if tv.isEmpty || !tryStart() { return }
        logView.text = ""
        refreshButtons()
        work.async {
            do {
                try block(tv)
            } catch {
                self.line((error as? LocalizedError)?.errorDescription ?? "Не выполнено")
            }
            self.endWork()
        }
    }

    private func cachedPackage() -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("mir-kino.wgt")
    }

    @objc private func copyIp() {
        guard !phoneIp.isEmpty else { return }
        UIPasteboard.general.string = phoneIp
        copyButton.setTitle("Адрес скопирован", for: .normal)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            self.copyButton.setTitle("Скопировать адрес", for: .normal)
        }
    }

    @objc private func scanTapped() {
        if phoneIp.isEmpty || Lan.rank(phoneIp) < 1 {
            statusLabel.text = "Поиск работает только в домашней сети Wi-Fi."
            return
        }
        if !tryStart() { return }
        selected = ""
        showTvs([])
        statusLabel.text = "Ищем телевизоры…"
        refreshButtons()
        let local = phoneIp
        work.async {
            let lock = NSLock()
            var found = [String]()
            Lan.scan(local: local, onProgress: { done, total in
                DispatchQueue.main.async { self.statusLabel.text = "Проверено \(done) из \(total)" }
            }, onFound: { ip in
                lock.lock()
                found.append(ip)
                let snapshot = found
                lock.unlock()
                DispatchQueue.main.async { self.showTvs(snapshot) }
            })
            lock.lock()
            let snapshot = found
            lock.unlock()
            self.endWork()
            DispatchQueue.main.async {
                if snapshot.isEmpty {
                    self.statusLabel.text = "Телевизор не ответил. Если iPhone спросил доступ к локальной сети, разрешите его и повторите поиск. Или впишите адрес телевизора ниже."
                } else {
                    self.statusLabel.text = "Найдено: \(snapshot.count)"
                }
            }
        }
    }

    @objc private func useManual() {
        let ip = (manualField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if Lan.rank(ip) < 1 {
            statusLabel.text = "Нужен адрес телевизора из домашней сети, например 192.168.0.20"
            return
        }
        if ip == phoneIp {
            statusLabel.text = "Это адрес телефона. Нужен адрес телевизора."
            return
        }
        selected = ""
        showTvs([ip])
        statusLabel.text = "Выбран \(ip)"
    }

    @objc private func pickTv(_ sender: UIButton) {
        guard let ip = sender.accessibilityIdentifier, !ip.isEmpty else { return }
        selected = ip
        let ips = tvStack.arrangedSubviews.compactMap { ($0 as? UIButton)?.accessibilityIdentifier }
        showTvs(ips)
    }

    @objc private func checkTapped() {
        runDevice { tv in
            self.line("Проверяем \(tv)…")
            try StoreInstall.probe(tvIp: tv) { self.line($0) }
        }
    }

    @objc private func installTapped() {
        runDevice { tv in
            let file = self.cachedPackage()
            self.line("Скачиваем пакет с магазина…")
            try StoreInstall.download(to: file) { sent, total in
                if total > 0 { self.line("Скачано \(sent / 1048576) из \(total / 1048576) МБ") }
            }
            self.line("Подключаемся к \(tv)…")
            try StoreInstall.install(tvIp: tv, wgt: file) { self.line($0) }
            self.line("Готово. Откройте приложение на телевизоре и выберите сервер.")
        }
    }

    @objc private func removeTapped() {
        runDevice { tv in
            let cached = self.cachedPackage()
            let size = (try? FileManager.default.attributesOfItem(atPath: cached.path)[.size] as? NSNumber)?.int64Value ?? 0
            let appId = size > 1024 ? StoreInstall.applicationId(wgt: cached) : StoreInstall.fallbackId
            try StoreInstall.uninstall(tvIp: tv, appId: appId) { self.line($0) }
            self.line("Если приложение осталось в Apps, перезагрузите телевизор.")
        }
    }
}
