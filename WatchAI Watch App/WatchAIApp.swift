//
//  WatchAIApp.swift
//  WatchAI Watch App
//
//  Created by Santiago Suarez on 11/6/26.
//

import SwiftUI

@main
struct WatchAI_Watch_AppApp: App {
    @StateObject private var store: ChatStore
    @StateObject private var sync: SyncManager

    init() {
        let store = ChatStore()
        _store = StateObject(wrappedValue: store)
        _sync = StateObject(wrappedValue: SyncManager(store: store))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(sync)
        }
    }
}
