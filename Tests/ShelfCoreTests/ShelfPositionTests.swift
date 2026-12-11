import CoreGraphics
import ShelfCore

func testShelfPosition() throws {
    let screen = CGRect(x: 40, y: 24, width: 1440, height: 900)
    let external = CGRect(x: -1920, y: -1080, width: 1920, height: 1080)
    let compact = CGSize(width: 440, height: 100)
    let expanded = CGSize(width: 640, height: 500)

    // The lower-left corner can travel 1,000 points horizontally and 800 vertically.
    // This frame is one quarter of the way across and three quarters of the way up.
    let initial = CGRect(x: 290, y: 624, width: 440, height: 100)
    let position = ShelfPosition(frame: initial, in: screen)
    try check(position.frame(size: compact, in: screen) == initial, "Posição • ida e volta no mesmo monitor")
    try check(position.frame(size: expanded, in: screen) == CGRect(x: 240, y: 324, width: 640, height: 500),
              "Posição • preservar a proporção ao expandir o painel")
    let moved = position.frame(size: compact, in: external)
    try check(moved == CGRect(x: -1550, y: -345, width: 440, height: 100),
              "Posição • outra resolução com origem negativa nos dois eixos")
    try check(ShelfPosition(frame: moved, in: external).frame(size: compact, in: screen) == initial,
              "Posição • retornar do monitor externo sem deslocamento")

    let fractional = ShelfPosition(frame: CGRect(x: 373, y: 291, width: 440, height: 100), in: screen)
    try check(fractional.frame(size: compact, in: external) == CGRect(x: -1427, y: -753, width: 440, height: 100),
              "Posição • arredondar coordenadas negativas para o ponto inteiro mais próximo")

    // Both exact corners and drags past the screen edges must stay attached
    // to the same corner when the display and the panel size change together.
    for right in [false, true] {
        for top in [false, true] {
            let corner = CGPoint(x: right ? 1040 : 40, y: top ? 824 : 24)
            let beyond = CGPoint(x: right ? 1800 : -600, y: top ? 1000 : -300)
            let expected = CGRect(x: right ? -640 : -1920, y: top ? -500 : -1080, width: 640, height: 500)
            for origin in [corner, beyond] {
                let anchored = ShelfPosition(frame: CGRect(origin: origin, size: compact), in: screen)
                try check(anchored.frame(size: expanded, in: external) == expected,
                          "Posição • respeitar o canto ao arrastar para \(origin)")
            }
        }
    }
    let pastLeft = ShelfPosition(frame: CGRect(x: -60, y: 624, width: 440, height: 100), in: screen)
    let pastTop = ShelfPosition(frame: CGRect(x: 290, y: 990, width: 440, height: 100), in: screen)
    try check(pastLeft.frame(size: expanded, in: screen).origin == CGPoint(x: 40, y: 324),
              "Posição • limitar a borda esquerda sem mover o eixo vertical")
    try check(pastTop.frame(size: expanded, in: screen).origin == CGPoint(x: 240, y: 424),
              "Posição • limitar a borda superior sem mover o eixo horizontal")

    try check(position.frame(size: external.size, in: external) == external,
              "Posição • o painel que ocupa a tela inteira começa na origem do monitor")
    let full = ShelfPosition(frame: screen, in: screen)
    try check(full.frame(size: screen.size, in: screen) == screen && external.contains(full.frame(size: compact, in: external)),
              "Posição • recuperar uma posição sem espaço livre nos dois eixos")
    let wide = ShelfPosition(frame: CGRect(x: 40, y: 624, width: 1440, height: 100), in: screen)
    try check(wide.frame(size: CGSize(width: 1440, height: 500), in: screen)
              == CGRect(x: 40, y: 324, width: 1440, height: 500),
              "Posição • largura igual à tela preserva a posição vertical")
}
