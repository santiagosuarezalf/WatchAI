//
//  WatchAIApp.swift
//  WatchAI
//
//  Created by Santiago Suarez on 11/6/26.
//

import SwiftUI

@main
struct WatchAIApp: App {
    @StateObject private var store: ChatStore
    @StateObject private var sync: SyncManager

    init() {
        let store = ChatStore()
        _store = StateObject(wrappedValue: store)
        _sync = StateObject(wrappedValue: SyncManager(store: store))
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(store)
                .environmentObject(sync)
        }
    }
}
