import Foundation
import LiteRT
import PofudukCore

/// The voice's four graphs from the model files in `Resources/Voice`. Loading takes a while; every call belongs to one queue.
final class LiteRTVoiceGraphs: VoiceGraphs {
    private let text: ModelFile
    private let align: ModelFile
    private let step: ModelFile
    private let decoder: ModelFile

    /// - Parameter packed: folder for the weights as this phone's processor wants them, 31 MB. Made on first use; every size of
    ///   a graph then shares them, and they are mapped instead of copied: a quarter of the memory.
    init(folder: URL, packed: URL, threads: Int) throws {
        let environment = try Environment()
        func file(_ name: String) throws -> ModelFile {
            try ModelFile(folder.appendingPathComponent(name), environment: environment, threads: threads,
                          packed: packed.appendingPathComponent(name))
        }
        text = try file("ema_text_multi_fp32.tflite")
        align = try file("ema_align_multi_fp32.tflite")
        step = try file("ema_step_multi_fp32.tflite")
        decoder = try file("ema_decoder_multi_fp16.tflite")
    }

    func text(ids: [Int32], mask: [Float], letters: Int) throws -> (features: [Float], durations: [Float]) {
        let size = try text.size("ema_text_L\(letters)")
        try size.write(ids, to: "ids")
        try size.write(mask, to: "mask")
        try text.run(size)
        return (try size.read("output_0"), try size.read("output_1"))
    }

    func align(features: [Float], letterPositions: [Float], framePositions: [Float], allow: [Float],
               letters: Int, frames: Int) throws -> [Float] {
        try align.run("ema_align_L\(letters)_T\(frames)",
                      ["h": features, "cg": letterPositions, "fg": framePositions, "allow": allow])
    }

    func step(x: [Float], condition: [Float], bc: [Float], sg: [Float], bias: [Float], frames: Int) throws -> [Float] {
        try step.run("ema_step_T\(frames)", ["x": x, "cond": condition, "bc": bc, "sg": sg, "fbias": bias])
    }

    func decode(latents: [Float], masks: [[Float]], frames: Int) throws -> [Float] {
        var inputs = ["z": latents]
        for (i, mask) in masks.enumerated() { inputs["m\(i)"] = mask }
        return try decoder.run("ema_decoder_P\(frames)", inputs)
    }
}

/// One model file, run on the phone's processor. It holds its graph in several sizes ("signatures").
private final class ModelFile {
    enum Fault: Error {
        case noSuchSize, noSuchName
    }

    /// The buffers of one size.
    final class Size {
        let index: Int
        /// In the order the graph takes and gives them.
        let inputs: [TensorBuffer], outputs: [TensorBuffer]
        private let places: [String: TensorBuffer], results: [String: TensorBuffer]

        init(_ model: CompiledModel, index: Int) throws {
            self.index = index
            inputs = try model.createInputBuffers(signatureIndex: index)
            outputs = try model.createOutputBuffers(signatureIndex: index)
            var places: [String: TensorBuffer] = [:], results: [String: TensorBuffer] = [:]
            for (i, buffer) in inputs.enumerated() { places[try model.inputName(inputIndex: i, signatureIndex: index)] = buffer }
            for (i, buffer) in outputs.enumerated() { results[try model.outputName(outputIndex: i, signatureIndex: index)] = buffer }
            self.places = places
            self.results = results
        }

        /// Fails when the graph wants another number of values.
        func write<T>(_ values: [T], to name: String) throws {
            guard let buffer = places[name] else { throw Fault.noSuchName }
            try buffer.write(values)
        }

        func read(_ name: String) throws -> [Float] {
            guard let buffer = results[name] else { throw Fault.noSuchName }
            return try buffer.read()
        }
    }

    private let model: CompiledModel
    private let indices: [String: Int]
    /// Made when first needed, and kept.
    private var sizes: [String: Size] = [:]

    init(_ file: URL, environment: Environment, threads: Int, packed: URL) throws {
        let cpu = try CpuOptions()
        try cpu.setNumThreads(threads)
        try cpu.setXNNPackWeightCachePath(packed.path)
        let options = try Options()
        try options.setHardwareAccelerators([.cpu])
        try options.addConcreteOptions(cpu)
        model = try CompiledModel(filePath: file.path, environment: environment, options: options)
        indices = Dictionary(try model.signatureKeys().enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func size(_ signature: String) throws -> Size {
        if let known = sizes[signature] { return known }
        guard let index = indices[signature] else { throw Fault.noSuchSize }
        let size = try Size(model, index: index)
        sizes[signature] = size
        return size
    }

    func run(_ size: Size) throws {
        try model.run(inputs: size.inputs, outputs: size.outputs, signatureIndex: size.index)
    }

    /// For the graphs with one result.
    func run(_ signature: String, _ inputs: [String: [Float]]) throws -> [Float] {
        let size = try self.size(signature)
        for (name, values) in inputs { try size.write(values, to: name) }
        try run(size)
        return try size.read("output_0")
    }
}
