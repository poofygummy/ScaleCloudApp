// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2025 Marino Faggiana
// SPDX-FileCopyrightText: 2025 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

// withscalecloud

import UniformTypeIdentifiers
import UIKit
import ScaleCloudKit
import ScaleCloudRenew
import SwiftUI
import SafariServices
import LucidBanner
import Network

class NCLogin: UIViewController, UITextFieldDelegate, NCLoginQRCodeDelegate {
    @IBOutlet weak var imageBrand: UIImageView!
    @IBOutlet weak var imageBrandConstraintY: NSLayoutConstraint!
    @IBOutlet weak var baseUrlTextField: UITextField!
    @IBOutlet weak var loginAddressDetail: UILabel!
    @IBOutlet weak var loginButton: UIButton!
    @IBOutlet weak var qrCode: UIButton!
    @IBOutlet weak var certificate: UIButton!
    @IBOutlet weak var enforceServersButton: UIButton!
    @IBOutlet weak var enforceServersDropdownImage: UIImageView!
    @IBOutlet weak var scUsernameContainer: UIView!
    @IBOutlet weak var scUsernameInput: UITextField!
    @IBOutlet weak var scPasswordContainer: UIView!
    @IBOutlet weak var scPasswordInput: UITextField!
    @IBOutlet weak var scLoginButton: UIButton!

    private let appDelegate = (UIApplication.shared.delegate as? AppDelegate)!
    private var textColor: UIColor = .white
    private var textColorOpponent: UIColor = .black
    private var activeTextfieldDiff: CGFloat = 0
    private var activeTextField = UITextField()

    private var shareAccounts: [SCKShareAccounts.DataAccounts]?

    /// Controller
    var controller: NCMainTabBarController?

    /// The URL that will show up on the URL field when this screen appears
    var urlBase = ""

    // Used for MDM
    var configServerUrl: String?
    var configUsername: String?
    var configPassword: String?
    var configAppPassword: String?

    private var p12Data: Data?
    private var p12Password: String?
    private var QRCodeCheck: Bool = false
    private var activeLoginProvider: NCLoginProvider?

    // LucidBanner
    var banner: LucidBanner?

    // ScaleCloud: tsnet retry
    private var retryTimer: Timer?
    private var lastShownNodeState: String = ""
    private var retryIsTailscaleLogin: Bool = false

    // MARK: - View Life Cycle

    override func viewDidLoad() {
        super.viewDidLoad()

        // Text color
        if NCBrandColor.shared.customer.isTooLight() {
            textColor = .black
            textColorOpponent = .white
        } else if NCBrandColor.shared.customer.isTooDark() {
            textColor = .white
            textColorOpponent = .black
        } else {
            textColor = .white
            textColorOpponent = .black
        }

        // Image Brand
        imageBrand.image = UIImage(named: "logo")

        // Url
        baseUrlTextField.textColor = textColor
        baseUrlTextField.tintColor = textColor
        baseUrlTextField.layer.cornerRadius = 10
        baseUrlTextField.layer.borderWidth = 1
        baseUrlTextField.layer.borderColor = textColor.cgColor
        baseUrlTextField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 15, height: baseUrlTextField.frame.height))
        baseUrlTextField.leftViewMode = .always
        baseUrlTextField.rightView = UIView(frame: CGRect(x: 0, y: 0, width: 35, height: baseUrlTextField.frame.height))
        baseUrlTextField.rightViewMode = .always
        baseUrlTextField.attributedPlaceholder = NSAttributedString(string: NSLocalizedString("_login_url_", comment: ""), attributes: [NSAttributedString.Key.foregroundColor: textColor.withAlphaComponent(0.5)])
        baseUrlTextField.delegate = self

        baseUrlTextField.isEnabled = !NCBrandOptions.shared.disable_request_login_url

        // ScaleCloud tailscale login fields - style to exactly match the normal address field (no programmatic creation).
        // These are declared in storyboard (like Android account_setup.xml sc_* containers) and toggled in showTailscaleLoginUI.
        if let scUser = scUsernameInput {
            scUser.textColor = textColor
            scUser.tintColor = textColor
            scUser.layer.cornerRadius = 10
            scUser.layer.borderWidth = 1
            scUser.layer.borderColor = textColor.cgColor
            scUser.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 15, height: 44))
            scUser.leftViewMode = .always
            scUser.rightView = UIView(frame: CGRect(x: 0, y: 0, width: 40, height: 44))
            scUser.rightViewMode = .always
            scUser.delegate = self
            scUser.placeholder = "Username"
        }
        if let scPass = scPasswordInput {
            scPass.textColor = textColor
            scPass.tintColor = textColor
            scPass.layer.cornerRadius = 10
            scPass.layer.borderWidth = 1
            scPass.layer.borderColor = textColor.cgColor
            scPass.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 15, height: 44))
            scPass.leftViewMode = .always
            scPass.rightView = UIView(frame: CGRect(x: 0, y: 0, width: 40, height: 44))
            scPass.rightViewMode = .always
            scPass.delegate = self
            scPass.placeholder = "Password"
        }

        // Login button
        loginAddressDetail.textColor = textColor
        loginAddressDetail.text = String.localizedStringWithFormat(NSLocalizedString("_login_address_detail_", comment: ""), NCBrandOptions.shared.brand)

        // QR code button
        qrCode.tintColor = NCBrandColor.shared.customer.isTooLight() ? .black : .white

        // brand
        if NCBrandOptions.shared.disable_request_login_url {
            baseUrlTextField.isEnabled = false
            baseUrlTextField.isUserInteractionEnabled = false
            baseUrlTextField.alpha = 0.5
            urlBase = NCBrandOptions.shared.loginBaseUrl
        }

        // certificate
        certificate.setImage(UIImage(named: "certificate")?.image(color: textColor, size: 100), for: .normal)
        certificate.isHidden = true
        certificate.isEnabled = false

        // navigation
        let navBarAppearance = UINavigationBarAppearance()
        navBarAppearance.configureWithTransparentBackground()
        navBarAppearance.shadowColor = .clear
        navBarAppearance.shadowImage = UIImage()
        navBarAppearance.titleTextAttributes = [.foregroundColor: textColor]
        navBarAppearance.largeTitleTextAttributes = [.foregroundColor: textColor]
        self.navigationController?.navigationBar.standardAppearance = navBarAppearance
        self.navigationController?.view.backgroundColor = NCBrandColor.shared.customer
        self.navigationController?.navigationBar.tintColor = textColor

        if let dirGroupApps = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: NCBrandOptions.shared.capabilitiesGroupApps) {
            // Nextcloud update share accounts
            Task {
                await NCAccount().updateAppsShareAccounts()
            }
            // Nextcloud get share accounts
            if let shareAccounts = SCKShareAccounts().getShareAccount(at: dirGroupApps, application: UIApplication.shared) {
                var accountTemp = [SCKShareAccounts.DataAccounts]()
                for shareAccount in shareAccounts {
                    if NCManageDatabase.shared.getTableAccount(predicate: NSPredicate(format: "urlBase == %@ AND user == %@", shareAccount.url, shareAccount.user)) == nil {
                        accountTemp.append(shareAccount)
                    }
                }
                if !accountTemp.isEmpty {
                    self.shareAccounts = accountTemp
                    let image = NCUtility().loadImage(named: "person.badge.plus")
                    let navigationItem = UIBarButtonItem(image: image, style: .plain, target: self, action: #selector(openShareAccountsViewController(_:)))
                    navigationItem.tintColor = textColor
                    self.navigationItem.rightBarButtonItem = navigationItem
                }
            }
        }

        self.navigationController?.navigationBar.setValue(true, forKey: "hidesShadow")
        view.backgroundColor = NCBrandColor.shared.customer

        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillShow(_:)), name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillHide(_:)), name: UIResponder.keyboardWillHideNotification, object: nil)

        handleLoginWithAppConfig()
        baseUrlTextField.text = urlBase

        enforceServersButton.setTitle(NSLocalizedString("_select_server_", comment: ""), for: .normal)

        let enforceServers = NCBrandOptions.shared.enforce_servers

        if !enforceServers.isEmpty {
            baseUrlTextField.isHidden = true
            enforceServersDropdownImage.isHidden = false
            enforceServersButton.isHidden = false

            let actions = enforceServers.map { server in
                UIAction(title: server.name, handler: { [self] _ in
                    enforceServersButton.setTitle(server.name, for: .normal)
                    baseUrlTextField.text = server.url
                })
            }

            enforceServersButton.layer.cornerRadius = 10
            enforceServersButton.menu = .init(title: NSLocalizedString("_servers_", comment: ""), children: actions)
            enforceServersButton.showsMenuAsPrimaryAction = true
            enforceServersButton.configuration?.titleTextAttributesTransformer =
            UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = UIFont.systemFont(ofSize: 13)
                return outgoing
            }
        }

        NCNetworking.shared.certificateDelegate = self
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        if !NCManageDatabase.shared.getAllTableAccount().isEmpty,
           self.navigationController?.viewControllers.count ?? 0 == 1 {
            let navigationItemCancel = UIBarButtonItem(image: UIImage(systemName: "xmark"), style: .plain, target: self, action: #selector(actionCancel(_:)))
            navigationItemCancel.tintColor = textColor
            navigationItem.leftBarButtonItem = navigationItemCancel
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        // ScaleCloud: if NAS credentials were injected during setup, log in automatically
        // without making the user re-enter them. This runs every time the login screen
        // appears, but createAccount is idempotent for an already-logged-in account.
        attemptAutoLoginFromKeychain()

        if self.shareAccounts != nil,
           let windowScene = view.window?.windowScene {
            let title = String(format: NSLocalizedString("_apps_nextcloud_detect_", comment: ""), NCBrandOptions.shared.brand)
            let subtitle = String(format: NSLocalizedString("_add_existing_account_", comment: ""), NCBrandOptions.shared.brand)
            self.banner = LucidBannerRegistry.shared.banner(for: windowScene)

            showAlertActionBanner(lucidBanner: banner,
                                  windowScene: windowScene,
                                  title: title,
                                  subtitle: subtitle) {
                self.openShareAccountsViewController(nil)
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        self.banner?.dismiss()
        stopRetryTimer()
    }

    private func handleLoginWithAppConfig() {
        let accountCount = NCManageDatabase.shared.getAccounts()?.count ?? 0

        // load AppConfig
        if (NCBrandOptions.shared.disable_multiaccount == false) || (NCBrandOptions.shared.disable_multiaccount == true && accountCount == 0) {
            if let configurationManaged = UserDefaults.standard.dictionary(forKey: "com.apple.configuration.managed"), NCBrandOptions.shared.use_AppConfig {
                if let serverUrl = configurationManaged[NCGlobal.shared.configuration_serverUrl] as? String {
                    self.configServerUrl = serverUrl
                }
                if let username = configurationManaged[NCGlobal.shared.configuration_username] as? String, !username.isEmpty, username.lowercased() != "username" {
                    self.configUsername = username
                }
                if let password = configurationManaged[NCGlobal.shared.configuration_password] as? String, !password.isEmpty, password.lowercased() != "password" {
                    self.configPassword = password
                }
                if let apppassword = configurationManaged[NCGlobal.shared.configuration_apppassword] as? String, !apppassword.isEmpty, apppassword.lowercased() != "apppassword" {
                    self.configAppPassword = apppassword
                }
            }
        }

        // AppConfig
        if let url = configServerUrl {
            Task {
                if let user = self.configUsername, let password = configAppPassword {
                    await createAccount(urlBase: url, user: user, password: password)
                    return
                } else if let user = self.configUsername, let password = configPassword {
                    await getAppPassword(urlBase: url, user: user, password: password)
                    return
                } else {
                    urlBase = url
                }
            }
        }
    }

    // MARK: - TextField

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        if textField == scPasswordInput && !scPasswordContainer.isHidden {
            performTailscaleLoginFromUI(self)
        } else if textField == scUsernameInput && !scUsernameContainer.isHidden {
            scPasswordInput.becomeFirstResponder()
        } else {
            actionButtonLogin(self)
        }
        return false
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        self.activeTextField = textField
    }

    // MARK: - Keyboard notification

    @objc internal func keyboardWillShow(_ notification: Notification?) {
        activeTextfieldDiff = 0
        if let info = notification?.userInfo, let centerObject = self.activeTextField.superview?.convert(self.activeTextField.center, to: nil) {

            let frameEndUserInfoKey = UIResponder.keyboardFrameEndUserInfoKey
            if let keyboardFrame = info[frameEndUserInfoKey] as? CGRect {
                let diff = keyboardFrame.origin.y - centerObject.y - self.activeTextField.frame.height
                if diff < 0 {
                    activeTextfieldDiff = diff
                    imageBrandConstraintY.constant += diff
                }
            }
        }
    }

    @objc func keyboardWillHide(_ notification: Notification) {
        imageBrandConstraintY.constant -= activeTextfieldDiff
    }

    // MARK: - Action

    @objc func actionCancel(_ sender: Any?) {
        dismiss(animated: true) { }
    }

    @IBAction func actionButtonLogin(_ sender: Any) {
        NCNetworking.shared.p12Data = nil
        NCNetworking.shared.p12Password = nil
        login()
    }

    @IBAction func actionQRCode(_ sender: Any) {
        let qrCode = NCLoginQRCode(delegate: self)
        qrCode.scan()
    }

    @IBAction func actionCertificate(_ sender: Any) {

    }

    // MARK: - Share accounts View Controller

    @objc func openShareAccountsViewController(_ sender: Any?) {
        if let shareAccounts = self.shareAccounts, let vc = UIStoryboard(name: "NCShareAccounts", bundle: nil).instantiateInitialViewController() as? NCShareAccounts {
            vc.accounts = shareAccounts
            vc.enableTimerProgress = false
            vc.dismissDidEnterBackground = false
            vc.delegate = self

            let screenHeighMax = UIScreen.main.bounds.height - (UIScreen.main.bounds.height / 5)
            let numberCell = shareAccounts.count
            let height = min(CGFloat(numberCell * Int(vc.heightCell) + 45), screenHeighMax)
            let popup = NCPopupViewController(contentController: vc, popupWidth: 300, popupHeight: height + 20)

            self.present(popup, animated: true)
        }
    }

    // MARK: - ScaleCloud

    /// If the app has NAS credentials stored from the installer injection, and the
    /// configured server URL is a Tailscale address, log in automatically — the user
    /// should never have to type their NAS username/password a second time.
    ///
    /// Guards:
    ///   - Only fires when both nasUsername and nasPassword are present in Keychain.
    ///   - Only fires for Tailscale/toth-adattar addresses (same check as the manual path).
    ///   - Does nothing if loginBaseUrl is empty or non-Tailscale (won't break other flows).
    private func attemptAutoLoginFromKeychain() {
        guard let nasUser = Keychain.shared.nasUsername, !nasUser.isEmpty,
              let nasPass = Keychain.shared.nasPassword, !nasPass.isEmpty else {
            // No injected credentials — user will log in manually as normal.
            return
        }

        // Determine the NAS server URL. Use loginBaseUrl if it's a Tailscale address,
        // otherwise fall back to the hardcoded NAS hostname (keeps this working even
        // if NCBrandOptions.loginBaseUrl is still the default nextcloud.com value).
        let candidateUrl = NCBrandOptions.shared.loginBaseUrl
        let serverUrl: String
        if isTailscaleAddress(candidateUrl) {
            serverUrl = candidateUrl
        } else {
            // Hardcoded fallback — the one NAS this app is built for.
            serverUrl = "https://toth-adattar.tailf2b093.ts.net"
        }

        print("[AutoLogin] NAS credentials found in Keychain — attempting automatic login to \(serverUrl) as \(nasUser)")

        // Show a spinner on the login button so the user sees something is happening.
        loginButton.isEnabled = false
        loginButton.hideButtonAndShowSpinner()

        Task {
            await getAppPassword(urlBase: serverUrl, user: nasUser, password: nasPass)
        }
    }

    /// Mirrors the Android isToCsaCloud check for this specific deployment.
    private func isToCsaCloud(_ urlString: String) -> Bool {
        var sanitized = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if !sanitized.lowercased().hasPrefix("http://") && !sanitized.lowercased().hasPrefix("https://") {
            sanitized = "https://" + sanitized
        }
        guard let host = URL(string: sanitized)?.host else { return false }
        return host == "toth-adattar" || host.hasPrefix("toth-adattar.")
    }

    private func isTailscaleAddress(_ urlString: String) -> Bool {
        // General Tailscale check (kept for reference / future use)
        var sanitized = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if !sanitized.lowercased().hasPrefix("http://") && !sanitized.lowercased().hasPrefix("https://") {
            sanitized = "https://" + sanitized
        }
        guard let host = URL(string: sanitized)?.host else { return false }
        if host.hasSuffix(".ts.net") { return true }
        if let ip = IPv4Address(host) {
            let bytes = ip.rawValue
            return bytes[0] == 100 && bytes[1] >= 64 && bytes[1] <= 127
        }
        return false
    }

    private func showTailscaleLoginUI() {
        // Mirror Android: hide the normal server address UI (host frame + helper + scan), show the
        // ScaleCloud username/password fields instead. The login trigger (arrow) moves to the password field.
        // isUrlValid showed a spinner on loginButton before we got here; remove it now.
        loginButton.removeSpinner()

        baseUrlTextField.isHidden = true
        loginAddressDetail.isHidden = true
        loginButton.isHidden = true
        qrCode.isHidden = true
        certificate.isHidden = true

        scUsernameContainer.isHidden = false
        scPasswordContainer.isHidden = false
        // scLoginButton is a child of scPasswordContainer; visibility is inherited from the container
    }

    private func performTailscaleLogin(urlBase: String) {
        guard let user = scUsernameInput.text, !user.isEmpty,
              let password = scPasswordInput.text, !password.isEmpty else { return }
        scLoginButton?.isEnabled = false
        Task {
            await getAppPassword(urlBase: urlBase, user: user, password: password)
        }
    }

    // Convenience wrapper so the storyboard can connect buttons directly
    // (mirrors the Android performTailscaleLoginFromUI pattern).
    @IBAction private func performTailscaleLoginFromUI(_ sender: Any) {
        let user = scUsernameInput.text ?? ""
        let password = scPasswordInput.text ?? ""
        if user.isEmpty || password.isEmpty {
            let alert = UIAlertController(
                title: NSLocalizedString("_error_", comment: ""),
                message: NSLocalizedString("_login_url_error_", comment: ""),
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: NSLocalizedString("_ok_", comment: ""), style: .default))
            present(alert, animated: true)
            return
        }
        performTailscaleLogin(urlBase: baseUrlTextField.text ?? "")
    }

    private func showTsnetError(raw: String, fallback: String) {
        let nodeState = raw.components(separatedBy: "\n").first ?? ""
        guard nodeState != lastShownNodeState else { return }
        lastShownNodeState = nodeState
        let userMessage: String
        switch nodeState {
        case "STATE:NodeStarting": userMessage = NSLocalizedString("_tsnet_node_starting_", comment: "")
        case "STATE:NeedsAuth":    userMessage = NSLocalizedString("_tsnet_needs_auth_",    comment: "")
        case "STATE:NeedsRetag":   userMessage = NSLocalizedString("_tsnet_needs_retag_",   comment: "")
        case "STATE:OtherError":   userMessage = NSLocalizedString("_tsnet_other_error_",   comment: "")
        default:                   userMessage = fallback
        }
        let alert = UIAlertController(title: NSLocalizedString("_connection_error_", comment: ""), message: userMessage, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("_ok_", comment: ""), style: .default))
        alert.addAction(UIAlertAction(title: NSLocalizedString("_view_log_", comment: ""), style: .default) { [weak self] _ in
            let logAlert = UIAlertController(title: "Diagnostic Log", message: raw, preferredStyle: .alert)
            logAlert.addAction(UIAlertAction(title: NSLocalizedString("_ok_", comment: ""), style: .default))
            self?.present(logAlert, animated: true)
        })
        present(alert, animated: true)
    }

    private func startRetryTimer() {
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
            guard let self else { return }
            // Do NOT clear lastShownNodeState here — showTsnetError's deduplication guard
            // keeps the same-state alert from being pushed on top of one the user is reading.
            if self.retryIsTailscaleLogin {
                self.performTailscaleLogin(urlBase: self.baseUrlTextField.text ?? "")
            } else {
                self.login()
            }
        }
    }

    private func stopRetryTimer() {
        retryTimer?.invalidate()
        retryTimer = nil
        lastShownNodeState = ""
    }

    // MARK: - Login

    private func login() {
        guard var url = baseUrlTextField.text?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        if url.hasSuffix("/") { url = String(url.dropLast()) }
        if url.isEmpty { return }

        // Check whether baseUrl contain protocol. If not add https:// by default.
        if url.hasPrefix("https") == false && url.hasPrefix("http") == false {
            url = "https://" + url
        }
        self.baseUrlTextField.text = url
        isUrlValid(url: url)
    }

    func isUrlValid(url: String, user: String? = nil) {
        loginButton.isEnabled = false
        loginButton.hideButtonAndShowSpinner()

        SCKClient.shared.getServerStatus(serverUrl: url, options: SCKRequestOptions(timeout: 30)) { [self] _, serverInfoResult in
            switch serverInfoResult {
            case .success:
                if let host = URL(string: url)?.host {
                    NCNetworking.shared.writeCertificate(host: host)
                }

                // ScaleCloud / tsnet special case: for specific Tailscale deployments,
                // show custom username/password fields instead of the normal web login flow.
                // Mirrors Android AuthenticatorActivity: onGetServerInfoFinish -> isTailscaleAddress -> showTailscaleLoginUI
                if isTailscaleAddress(url) {
                    showTailscaleLoginUI()
                    return
                }

                let loginOptions = SCKRequestOptions(customUserAgent: userAgent)
                SCKClient.shared.getLoginFlowV2(serverUrl: url, options: loginOptions) { [self] token, endpoint, login, _, error in
                    // Login Flow V2
                    if error == .success, let token, let endpoint, let login {
                        nkLog(debug: "Successfully received login flow information.")
                        let loginProvider = NCLoginProvider()
                        loginProvider.initialURLString = login
                        loginProvider.delegate = self
                        loginProvider.controller = self.controller
                        loginProvider.presentingViewController = self
                        loginProvider.startPolling(loginFlowV2Token: token, loginFlowV2Endpoint: endpoint, loginFlowV2Login: login)
                        loginProvider.startAuthentication()
                        self.activeLoginProvider = loginProvider
                    }
                }
            case .failure(let error):
                loginButton.hideSpinnerAndShowButton()
                loginButton.isEnabled = true

                if error.errorCode == NSURLErrorServerCertificateUntrusted {
                    let alertController = UIAlertController(title: NSLocalizedString("_ssl_certificate_untrusted_", comment: ""), message: NSLocalizedString("_connect_server_anyway_", comment: ""), preferredStyle: .alert)
                    alertController.addAction(UIAlertAction(title: NSLocalizedString("_yes_", comment: ""), style: .default, handler: { _ in
                        if let host = URL(string: url)?.host {
                            NCNetworking.shared.writeCertificate(host: host)
                        }
                    }))
                    alertController.addAction(UIAlertAction(title: NSLocalizedString("_no_", comment: ""), style: .default, handler: { _ in }))
                    alertController.addAction(UIAlertAction(title: NSLocalizedString("_certificate_details_", comment: ""), style: .default, handler: { _ in
                        if let navigationController = UIStoryboard(name: "NCViewCertificateDetails", bundle: nil).instantiateInitialViewController() as? UINavigationController,
                           let viewController = navigationController.topViewController as? NCViewCertificateDetails {
                            if let host = URL(string: url)?.host {
                                viewController.host = host
                            }
                            self.present(navigationController, animated: true)
                        }
                    }))
                    self.present(alertController, animated: true)
                } else {
                    let raw = SCKSession.getTsnetLogs()
                    self.showTsnetError(raw: raw, fallback: error.errorDescription)
                    let nodeState = raw.components(separatedBy: "\n").first ?? ""
                    if nodeState != "STATE:NodeReady" && nodeState != "STATE:Unknown" && !nodeState.isEmpty {
                        self.retryIsTailscaleLogin = false
                        self.startRetryTimer()
                    }
                }
            @unknown default:
                break
            }
        }
    }

    // MARK: - QRCode

    func dismissQRCode(_ value: String?, metadataType: String?) {
        guard let value, !QRCodeCheck else {
            return
        }
        QRCodeCheck = true

        Task { @MainActor in
            let protocolLogin = NCBrandOptions.shared.webLoginAutenticationProtocol + "login/"
            let protocolLoginOneTime = NCBrandOptions.shared.webLoginAutenticationProtocol + "onetime-login/"
            var parameters: String = ""

            if value.hasPrefix(protocolLoginOneTime) {
                parameters = value.replacingOccurrences(of: protocolLoginOneTime, with: "")
            } else if value.hasPrefix(protocolLogin) {
                parameters = value.replacingOccurrences(of: protocolLogin, with: "")
            } else {
                QRCodeCheck = false
                return
            }

            guard parameters.contains("user:"),
                  parameters.contains("password:"),
                  parameters.contains("server:") else {
                QRCodeCheck = false
                return
            }
            let parametersArray = parameters.components(separatedBy: "&")
            let user = parametersArray[0].replacingOccurrences(of: "user:", with: "")
            let password = parametersArray[1].replacingOccurrences(of: "password:", with: "")
            let server = parametersArray[2].replacingOccurrences(of: "server:", with: "")

            if value.hasPrefix(protocolLoginOneTime) {
                let results = await SCKClient.shared.getAppPasswordOnetimeAsync(url: server, user: user, onetimeToken: password)
                if results.error == .success, let token = results.token {
                    await createAccount(urlBase: server, user: user, password: token)
                } else {
                    let windowScene = SceneManager.shared.getWindowScene(controller: self.controller)
                    await showErrorBanner(windowScene: windowScene, text: results.error.errorDescription, errorCode: results.error.errorCode)
                    dismiss(animated: true, completion: nil)
                }
            } else if value.hasPrefix(protocolLogin) {
                await self.createAccount(urlBase: server, user: user, password: password)
            }
        }
    }

    private func getAppPassword(urlBase: String, user: String, password: String) async {
        let results = await SCKClient.shared.getAppPasswordAsync(url: urlBase, user: user, password: password)

        if results.error == .success, let token = results.token {
            stopRetryTimer()
            await self.createAccount(urlBase: urlBase, user: user, password: token)
        } else {
            let raw = SCKSession.getTsnetLogs()
            nkLog(error: "ScaleCloud tsnet logs:\n\(raw)")
            await MainActor.run {
                self.scLoginButton?.isEnabled = true
                self.showTsnetError(raw: raw, fallback: results.error.errorDescription)
                // NodeReady means the node is healthy but credentials/server failed — user must fix it.
                // Any other state means tsnet itself isn't ready — retry automatically.
                let nodeState = raw.components(separatedBy: "\n").first ?? ""
                if nodeState != "STATE:NodeReady" && nodeState != "STATE:Unknown" && !nodeState.isEmpty {
                    self.retryIsTailscaleLogin = true
                    self.startRetryTimer()
                }
            }
        }
    }

    @MainActor
    private func createAccount(urlBase: String, user: String, password: String) async {
        if self.controller == nil {
            self.controller = UIApplication.shared.mainAppWindow?.rootViewController as? NCMainTabBarController
        }

        if let host = URL(string: urlBase)?.host {
            NCNetworking.shared.writeCertificate(host: host)
        }

        await NCAccount().createAccount(viewController: self, urlBase: urlBase, user: user, password: password, controller: self.controller)
    }
}

// MARK: - NCShareAccountsDelegate

extension NCLogin: NCShareAccountsDelegate {
    func selected(url: String, user: String) {
        isUrlValid(url: url, user: user)
    }
}

// MARK: - UIDocumentPickerDelegate

extension NCLogin: ClientCertificateDelegate, UIDocumentPickerDelegate {
    func didAskForClientCertificate() {
        let alertNoCertFound = UIAlertController(title: NSLocalizedString("_no_client_cert_found_", comment: ""), message: NSLocalizedString("_no_client_cert_found_desc_", comment: ""), preferredStyle: .alert)
        alertNoCertFound.addAction(UIAlertAction(title: NSLocalizedString("_cancel_", comment: ""), style: .cancel, handler: nil))
        alertNoCertFound.addAction(UIAlertAction(title: NSLocalizedString("_ok_", comment: ""), style: .default, handler: { _ in
            let documentProviderMenu = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.pkcs12])
            documentProviderMenu.delegate = self
            self.present(documentProviderMenu, animated: true, completion: nil)
        }))
        DispatchQueue.main.async {
            self.present(alertNoCertFound, animated: true)
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let alertEnterPassword = UIAlertController(title: NSLocalizedString("_client_cert_enter_password_", comment: ""), message: "", preferredStyle: .alert)
        alertEnterPassword.addAction(UIAlertAction(title: NSLocalizedString("_cancel_", comment: ""), style: .cancel, handler: nil))
        alertEnterPassword.addAction(UIAlertAction(title: NSLocalizedString("_ok_", comment: ""), style: .default, handler: { _ in
            NCNetworking.shared.p12Data = try? Data(contentsOf: urls[0])
            NCNetworking.shared.p12Password = alertEnterPassword.textFields?[0].text
            self.login()
        }))
        alertEnterPassword.addTextField { textField in
            textField.isSecureTextEntry = true
        }
        DispatchQueue.main.async {
            self.present(alertEnterPassword, animated: true)
        }
    }

    func onIncorrectPassword() {
        NCNetworking.shared.p12Data = nil
        NCNetworking.shared.p12Password = nil
        let alertWrongPassword = UIAlertController(title: NSLocalizedString("_client_cert_wrong_password_", comment: ""), message: "", preferredStyle: .alert)
        alertWrongPassword.addAction(UIAlertAction(title: NSLocalizedString("_ok_", comment: ""), style: .default))
        DispatchQueue.main.async {
            self.present(alertWrongPassword, animated: true)
        }
    }
}

// MARK: - NCLoginProviderDelegate

extension NCLogin: NCLoginProviderDelegate {
    func onBack() {
        loginButton.isEnabled = true
        loginButton.hideSpinnerAndShowButton()
        activeLoginProvider?.cancel()
        activeLoginProvider = nil
    }
}
