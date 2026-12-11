import Foundation
import ShelfCore

func testFolderRules() throws {
    var rules = FolderRules()
    try check(rules.inferUnmatched && rules.entries.isEmpty, "Pastas • configuração inicial")
    try check(rules.group(for: "/Users/example/Projects/app") == .work
              && rules.group(for: "/Users/example/Projects/Personal/app") == .personal
              && rules.group(for: "/Users/example/Arquivos") == .other,
              "Pastas • preservar a classificação anterior sem regras")

    let root = "/Dados/Criação e pesquisa"
    let child = root + "/Estúdio 2"
    let project = child + "/vídeos/edição"
    rules.assign(root + "/", to: .work)
    try check(rules.group(for: root) == .work && rules.group(for: project) == .work,
              "Pastas • incluir a própria pasta e seus descendentes, com espaços e acentos")
    try check(rules.group(for: root + " antiga/app") == .other,
              "Pastas • um prefixo de nome não é uma pasta ancestral")
    try check(rules.group(for: root + "/Personal/app") == .work,
              "Pastas • uma regra explícita prevalece sobre a inferência")

    rules.assign(root + "/./rascunhos/../Estúdio 2/", to: .personal)
    try check(rules.group(for: child) == .personal && rules.group(for: project) == .personal,
              "Pastas • uma subpasta mais específica prevalece sobre a pasta superior")
    try check(rules.group(for: root + "/./Estúdio 2/vídeos/../") == .personal
              && rules.group(for: child + "/../outra") == .work
              && rules.group(for: child + "0") == .work,
              "Pastas • normalizar o caminho consultado antes de comparar componentes")
    var reversed = FolderRules()
    reversed.assign(child, to: .personal)
    reversed.assign(root, to: .work)
    try check(reversed.group(for: project) == .personal && reversed.group(for: root) == .work,
              "Pastas • a ordem de cadastro não altera a precedência")

    rules.assign(child, to: .personal)
    rules.assign(child + "/./", to: .work)
    try check(rules.entries.count == 2 && rules.entries.contains { $0.path == child && $0.group == .work }
              && rules.group(for: project) == .work, "Pastas • reatribuir uma regra sem criar duplicatas")
    rules.remove(child + "/")
    try check(rules.entries.count == 1 && rules.group(for: project) == .work,
              "Pastas • remover um caminho equivalente preserva a regra superior")
    rules.assign(child, to: .personal)
    rules.remove(child)
    try check(rules.group(for: project) == .work, "Pastas • voltar à regra superior ao remover a exceção")

    let homeFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Área de teste").path
    rules.assign("~/Área de teste", to: .personal)
    try check(rules.group(for: homeFolder + "/projeto") == .personal, "Pastas • expandir o til na regra")
    rules.assign(homeFolder, to: .work)
    try check(rules.entries.count == 2 && rules.group(for: "~/Área de teste/sub") == .work,
              "Pastas • til e caminho absoluto identificam a mesma regra")
    rules.remove("~/Área de teste/")
    try check(rules.entries.count == 1, "Pastas • remover uma regra pelo caminho abreviado")

    var volume = FolderRules()
    volume.assign("/", to: .personal)
    try check(volume.group(for: "/") == .personal && volume.group(for: "/Dados/app") == .personal,
              "Pastas • a raiz do sistema também inclui os descendentes")
    try check(volume.group(for: "") == .other, "Pastas • uma sessão sem caminho não herda a raiz")

    rules.assign(child, to: .personal)
    rules.inferUnmatched = false
    let unmatched = "/Users/example/Projects/outro"
    try check(rules.group(for: unmatched) == .other && rules.group(for: "/Personal/outro") == .other
              && rules.group(for: project) == .personal, "Pastas • desligar a inferência preserva as regras explícitas")
    let suite = "SessionShelf.folder-tests." + UUID().uuidString
    guard let defaults = UserDefaults(suiteName: suite) else { throw CocoaError(.fileReadUnknown) }
    defer { defaults.removePersistentDomain(forName: suite) }
    try check(FolderRules.load(from: defaults) == FolderRules(), "Pastas • preferências novas não alteram os grupos")
    rules.save(to: defaults)
    let restored = FolderRules.load(from: defaults)
    try check(restored == rules && !restored.inferUnmatched && restored.group(for: project) == .personal,
              "Pastas • restaurar regras e classificação automática nas preferências")
    var empty = FolderRules()
    empty.inferUnmatched = false
    empty.save(to: defaults)
    try check(FolderRules.load(from: defaults).group(for: unmatched) == .other,
              "Pastas • manter a inferência desligada mesmo sem regras")

    func session(_ id: String, _ path: String) -> Session {
        Session(provider: .claude, externalID: id, title: id, directory: path, message: "",
                status: .review, updatedAt: Date(timeIntervalSince1970: 100), revision: "1")
    }
    let one = session("one", project), two = session("two", project)
    let team = session("team", root), unknown = session("unknown", unmatched)
    let all = [one, two, team, unknown]
    var queue = QueueState()
    try check(queue.group(unknown) == .work && queue.group(unknown, rules: rules) == .other,
              "Pastas • a fila aceita regras sem alterar o comportamento padrão")
    queue.apply(.assign(.work), to: one)
    try check(queue.group(one, rules: rules) == .work && queue.group(two, rules: rules) == .personal,
              "Pastas • a escolha manual afeta só a sessão selecionada")
    queue.apply(.assign(.other), to: one)
    try check(queue.group(one, rules: rules) == .other, "Pastas • Sem grupo também é uma escolha explícita")
    try check(queue.rows(all, rules: rules).filter(\.hasManualGroup).map(\.id) == [one.id],
              "Pastas • marcar apenas a sessão com escolha manual")
    func ids(_ group: ShelfCore.Group) -> Set<String> {
        Set(queue.rows(all, group: group, rules: rules).map(\.id))
    }
    try check(ids(.personal) == [two.id] && ids(.work) == [team.id] && ids(.other) == [one.id, unknown.id],
              "Pastas • filtros usam o grupo efetivo de cada sessão")
    queue.apply(.assign(nil), to: one)
    try check(!queue.rows(all, rules: rules).contains(where: \.hasManualGroup),
              "Pastas • desmarcar a escolha manual ao voltar à regra")
    try check(queue.group(one, rules: rules) == .personal && ids(.personal) == [one.id, two.id]
              && ids(.other) == [unknown.id], "Pastas • remover a escolha manual restaura a regra nos filtros")
}
