// Compiles a .mlmodel into a .mlmodelc folder:  swift scripts/compile-model.swift in.mlmodel out.mlmodelc
import CoreML
import Foundation

let args = CommandLine.arguments
guard args.count == 3 else { print("usage: compile-model in.mlmodel out.mlmodelc"); exit(2) }
let compiled = try MLModel.compileModel(at: URL(fileURLWithPath: args[1]))
let out = URL(fileURLWithPath: args[2])
try? FileManager.default.removeItem(at: out)
try FileManager.default.moveItem(at: compiled, to: out)
print("Compiled model → \(out.path)")
