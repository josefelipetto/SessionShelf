import ServiceManagement
import ShelfCore

private final class FakeLoginItem: LoginItemService {
    enum Failure: Error { case denied }
    var status: SMAppService.Status = .notRegistered
    var nextStatus: SMAppService.Status = .enabled
    var fail = false
    var calls: [Bool] = []

    func register() throws { try apply(true) }
    func unregister() throws { try apply(false) }

    private func apply(_ enabled: Bool) throws {
        calls.append(enabled)
        status = nextStatus
        if fail { throw Failure.denied }
    }
}

func testLoginItem() throws {
    let item = FakeLoginItem()
    try check(item.setOpenAtLogin(false) == .notRegistered && item.calls.isEmpty, "Início automático • padrão")
    try check(item.setOpenAtLogin(true) == .enabled && item.calls == [true], "Início automático • registrar")
    try check(item.setOpenAtLogin(true) == .enabled && item.calls == [true], "Início automático • já ativado")
    item.nextStatus = .notRegistered
    try check(item.setOpenAtLogin(false) == .notRegistered && item.calls == [true, false],
              "Início automático • remover")

    item.nextStatus = .requiresApproval
    try check(item.setOpenAtLogin(true) == .requiresApproval, "Início automático • aguardar o macOS")
    try check(item.setOpenAtLogin(true) == .requiresApproval && item.calls.count == 3,
              "Início automático • não registrar de novo se faltar aprovação")
    item.status = .notRegistered
    item.fail = true
    try check(item.setOpenAtLogin(true) == .requiresApproval, "Início automático • aprovação após erro")
    item.status = .enabled
    item.nextStatus = .enabled
    do {
        _ = try item.setOpenAtLogin(false)
        throw CheckFailure(description: "Início automático • falha ao remover deve ser informada")
    } catch FakeLoginItem.Failure.denied {}
    item.status = .notFound
    item.nextStatus = .notFound
    do {
        _ = try item.setOpenAtLogin(true)
        throw CheckFailure(description: "Início automático • registro indisponível deve ser informado")
    } catch FakeLoginItem.Failure.denied {}
    item.fail = false
    do {
        _ = try item.setOpenAtLogin(true)
        throw CheckFailure(description: "Início automático • não confirmar um registro ausente")
    } catch LoginItemError.unconfirmed {}
    item.nextStatus = .enabled
    try check(item.setOpenAtLogin(true) == .enabled, "Início automático • registrar app ainda não encontrado")
}
