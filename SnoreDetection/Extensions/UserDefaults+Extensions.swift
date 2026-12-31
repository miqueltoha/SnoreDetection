//
//  UserDefaults+Extensions.swift
//  SnoreDetection
//
//  Created by Miquel Toha Perera on 19/3/25.
//

import Foundation

extension UserDefaults {
  private enum Keys {
    static let userId = "userId"
    static let userName = "userName"
    static let userEmail = "userEmail"
    static let isLoggedIn = "isLoggedIn"
    static let anonymousUserId = "anonymousUserId"
    static let hasCompletedOnboarding = "hasCompletedOnboarding"
  }
  
  var userId: String? {
    get { string(forKey: Keys.userId) }
    set { set(newValue, forKey: Keys.userId) }
  }
  
  var userName: String? {
    get { string(forKey: Keys.userName) }
    set { set(newValue, forKey: Keys.userName) }
  }
  
  var userEmail: String? {
    get { string(forKey: Keys.userEmail) }
    set { set(newValue, forKey: Keys.userEmail) }
  }
  
  var isLoggedIn: Bool {
    get { bool(forKey: Keys.isLoggedIn) }
    set { set(newValue, forKey: Keys.isLoggedIn) }
  }

  var anonymousUserId: String {
    if let storedValue = string(forKey: Keys.anonymousUserId) {
      return storedValue
    }

    let newValue = UUID().uuidString
    set(newValue, forKey: Keys.anonymousUserId)
    return newValue
  }

  var hasCompletedOnboarding: Bool {
    get { bool(forKey: Keys.hasCompletedOnboarding) }
    set { set(newValue, forKey: Keys.hasCompletedOnboarding) }
  }
  
  func clearUserData() {
    removeObject(forKey: Keys.userId)
    removeObject(forKey: Keys.userName)
    removeObject(forKey: Keys.userEmail)
    removeObject(forKey: Keys.isLoggedIn)
    removeObject(forKey: Keys.anonymousUserId)
    removeObject(forKey: Keys.hasCompletedOnboarding)
  }
}
