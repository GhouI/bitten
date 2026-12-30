// StoreKit's Swift API without an App Store: nothing was bought and nothing
// can be, requests fail, and waiting for news lasts until it is cancelled.
import AppKit
import StoreKit

private final class Flag: @unchecked Sendable { var value = 0 }

private func wait(_ body: @escaping @Sendable () async -> Int) -> Int {
  let bad = Flag(), done = DispatchSemaphore(value: 0)
  Task.detached {
    bad.value = await body()
    done.signal()
  }
  return done.wait(timeout: .now() + 10) == .success ? bad.value : 1 << 20
}

@_silgen_name("swl_store_empty") public func empty() -> Int {
  return wait {
    var bad = 0
    if AppStore.canMakePayments { bad |= 1 }
    for await _ in Transaction.all { bad |= 2 }
    for await _ in Transaction.currentEntitlements { bad |= 4 }
    for await _ in Transaction.unfinished { bad |= 8 }
    if await Transaction.latest(for: "one") != nil { bad |= 16 }
    if await Storefront.current != nil { bad |= 32 }
    if await Product.SubscriptionInfo.isEligibleForIntroOffer(for: "group") { bad |= 64 }
    if (try? await Product.SubscriptionInfo.status(for: "group"))?.isEmpty != true { bad |= 128 }
    return bad
  }
}

@_silgen_name("swl_store_fails") public func fails() -> Int {
  return wait {
    var bad = 0
    do {
      _ = try await Product.products(for: ["one", "two"])
      bad |= 1
    } catch StoreKitError.networkError(let error) {
      if error.code != .cannotConnectToHost { bad |= 2 }
    } catch { bad |= 4 }
    if (try? await Product.products(for: []))?.isEmpty != true { bad |= 8 }
    do {
      try await AppStore.sync()
      bad |= 16
    } catch { if !(error is StoreKitError) || error.localizedDescription.isEmpty { bad |= 32 } }
    if (try? await AppTransaction.shared) != nil { bad |= 64 }
    return bad
  }
}

@_silgen_name("swl_store_updates") public func updates() -> Int {
  return wait {
    let heard = Flag()
    let listener = Task {
      for await result in Transaction.updates {
        heard.value += 1
        if case .verified(let transaction) = result { await transaction.finish() }
      }
      heard.value += 100
    }
    try? await Task.sleep(nanoseconds: 50_000_000)
    var bad = heard.value == 0 ? 0 : 1
    listener.cancel()
    await listener.value
    if heard.value != 100 { bad |= 2 }
    return bad
  }
}

@_silgen_name("swl_store_values") public func values() -> Int {
  var bad = 0
  let token = UUID()
  let options: Set<Product.PurchaseOption> = [.quantity(2), .quantity(2), .quantity(3), .appAccountToken(token), .appAccountToken(token)]
  if options.count != 3 || !options.contains(.quantity(3)) { bad |= 1 }
  if Product.ProductType.consumable == .nonConsumable || Product.ProductType(rawValue: "Consumable") != .consumable { bad |= 2 }
  let period = Product.SubscriptionPeriod.everySixMonths
  if period.unit != .month || period.value != 6 { bad |= 4 }
  let start = Date(timeIntervalSince1970: 0)
  let week = Product.SubscriptionPeriod.weekly.dateRange(referenceDate: start)
  if week.lowerBound != start || week.upperBound.timeIntervalSince(start) != 7 * 86400 { bad |= 8 }
  let result = VerificationResult<Int>.unverified(4, .invalidSignature)
  if result.unsafePayloadValue != 4 || (try? result.payloadValue) != nil { bad |= 16 }
  if (try? VerificationResult.verified(5).payloadValue) != 5 { bad |= 32 }
  let none: VerificationResult<Transaction>? = nil
  if none != nil || String(describing: type(of: none)) != "Optional<VerificationResult<Transaction>>" { bad |= 64 }
  return bad
}
