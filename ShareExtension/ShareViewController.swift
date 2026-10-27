//
//  ShareViewController.swift
//  ShareExtension
//
//  Created by novruzoff on 2026-10-05.
//

import UIKit
import SwiftUI
import PenknifeCore
import PenknifeTools
import LinkCleaner

/// The Share Extension's principal class: loads the shared items and hosts
/// the SwiftUI share interface.
final class ShareViewController: UIViewController {

    override func viewDidLoad() {
        super.viewDidLoad()

        let session: ShareSession
        do {
            session = ShareSession(registry: try ToolRegistry(ToolCatalog.engines))
        } catch {
            session = ShareSession(state: .failed(message: error.localizedDescription))
        }

        let rootView = ShareRootView(
            session: session,
            // Both ways out delete this share's scratch files first.
            onDone: { [weak self] in
                session.cleanUp()
                self?.extensionContext?.completeRequest(returningItems: nil)
            },
            onCancel: { [weak self] in
                session.cleanUp()
                self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
            }
        )

        let host = UIHostingController(rootView: rootView)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        host.didMove(toParent: self)

        let context = extensionContext
        Task {
            await session.load(from: context)
        }
    }
}
