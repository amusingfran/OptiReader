import Foundation
import ReaderPDF

// Uso: tutorialgen <salida.pdf>  — regenera el PDF del tutorial (Resources/Tutorial.pdf).
guard CommandLine.arguments.count > 1 else { print("uso: tutorialgen <salida.pdf>"); exit(1) }
do { try TutorialBuilder.write(to: URL(fileURLWithPath: CommandLine.arguments[1])); print("OK \(CommandLine.arguments[1])") }
catch { print("error: \(error)"); exit(1) }
