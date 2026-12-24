#!/usr/bin/env python3
"""Turns a clean translation model (Core ML, for iPhone) into ONNX, for Android.

    pip install coremltools onnx numpy
    tool/clean_model/to_onnx.py MIGAN.mlmodel MIGAN.onnx

Weights stay as small as they are stored (half floats or 8 bits); ONNX Runtime
widens them when it opens the file. Only the layers the two models use are
known; another one stops the script.
"""

import sys

import numpy as np
from coremltools.proto import Model_pb2
from onnx import TensorProto, checker, helper, numpy_helper, save

FLOAT = TensorProto.FLOAT


class Graph:
    def __init__(self):
        self.nodes, self.constants, self.count = [], [], 0

    def name(self, hint):
        self.count += 1
        return f"{hint}_{self.count}"

    def constant(self, values, hint="c"):
        name = self.name(hint)
        self.constants.append(numpy_helper.from_array(np.asarray(values), name))
        return name

    def add(self, op, inputs, output=None, **attributes):
        output = output or self.name(op)
        self.nodes.append(helper.make_node(op, inputs, [output], **attributes))
        return output

    def number(self, value):
        return self.constant(np.array(value, np.float32))

    def weights(self, stored, shape, channels=0):
        """Stored weights as a float tensor of [shape], scaled along [channels]."""
        size = int(np.prod(shape))
        if len(stored.floatValue):
            return self.constant(np.array(stored.floatValue, np.float32).reshape(shape), "w")
        if len(stored.float16Value):
            half = np.frombuffer(stored.float16Value, np.float16).reshape(shape)
            return self.add("Cast", [self.constant(half, "w")], to=FLOAT)
        packed = stored.quantization
        assert packed.numberOfBits == 8 and packed.WhichOneof("QuantizationType") == "linearQuantization"
        eight = np.frombuffer(stored.rawValue, np.uint8)
        assert eight.size == size
        linear = packed.linearQuantization
        each = [-1 if i == channels else 1 for i in range(len(shape))]
        along = lambda v: np.array(v, np.float32).reshape(each if len(v) > 1 else [])
        wide = self.add("Cast", [self.constant(eight.reshape(shape), "w")], to=FLOAT)
        wide = self.add("Mul", [wide, self.constant(along(linear.scale))])
        return self.add("Add", [wide, self.constant(along(linear.bias))])


def convert(model):
    net = model.neuralNetwork
    g = Graph()

    def convolution(p, inputs, out):
        groups = max(1, p.nGroups)
        first = p.kernelChannels if p.isDeconvolution else p.outputChannels
        second = p.outputChannels // groups if p.isDeconvolution else p.kernelChannels
        shape = [first, second, *p.kernelSize]
        w = [*inputs, g.weights(p.weights, shape, channels=1 if p.isDeconvolution else 0)]
        if p.hasBias:
            w.append(g.weights(p.bias, [p.outputChannels]))
        edges = p.valid.paddingAmounts.borderAmounts
        pads = [e.startEdgeSize for e in edges] + [e.endEdgeSize for e in edges]
        g.add(
            "ConvTranspose" if p.isDeconvolution else "Conv", w, out,
            kernel_shape=list(p.kernelSize), strides=list(p.stride) or [1, 1],
            dilations=list(p.dilationFactor) or [1, 1], group=groups, pads=pads or [0] * 4,
        )

    def activation(p, inputs, out):
        kind = p.WhichOneof("NonlinearityType")
        if kind == "linear":
            scaled = g.add("Mul", [*inputs, g.number(p.linear.alpha)])
            g.add("Add", [scaled, g.number(p.linear.beta)], out)
        elif kind == "leakyReLU":
            g.add("LeakyRelu", inputs, out, alpha=p.leakyReLU.alpha)
        else:
            g.add({"ReLU": "Relu", "sigmoid": "Sigmoid"}[kind], inputs, out)

    def arithmetic(op):
        # One input: with the layer's own number.
        return lambda p, inputs, out: g.add(op, inputs if len(inputs) > 1 else [*inputs, g.number(p.alpha)], out)

    def compared(op):
        def add(p, inputs, out):
            other = inputs if len(inputs) > 1 else [*inputs, g.number(p.alpha)]
            g.add("Cast", [g.add(op, other)], out, to=FLOAT)
        return add

    def padding(p, inputs, out):
        edges = p.paddingAmounts.borderAmounts
        pads = [0, 0] + [e.startEdgeSize for e in edges] + [0, 0] + [e.endEdgeSize for e in edges]
        kind = p.WhichOneof("PaddingType")
        rest = [g.number(p.constant.value)] if kind == "constant" else []
        g.add("Pad", [*inputs, g.constant(np.array(pads, np.int64)), *rest], out,
              mode={"constant": "constant", "reflection": "reflect"}[kind])

    def upsample(p, inputs, out):
        assert p.mode == 0  # nearest
        scales = g.constant(np.array([1, 1, *p.scalingFactor], np.float32))
        g.add("Resize", [*inputs, "", scales], out, mode="nearest",
              coordinate_transformation_mode="asymmetric", nearest_mode="floor")

    def where(p, inputs, out):
        g.add("Where", [g.add("Cast", [inputs[0]], to=TensorProto.BOOL), *inputs[1:]], out)

    def concat_nd(p, inputs, out):
        # Interleaved: a0 b0 a1 b1 ... along the channels.
        assert p.interleave and p.axis == 1
        axis = g.constant(np.array([2], np.int64))
        both = g.add("Concat", [g.add("Unsqueeze", [i, axis]) for i in inputs], axis=2)
        shape = g.add("Shape", [inputs[0]])
        tail = g.add("Slice", [shape, g.constant(np.array([2], np.int64)), g.constant(np.array([4], np.int64))])
        target = g.add("Concat", [g.constant(np.array([1, -1], np.int64)), tail], axis=0)
        g.add("Reshape", [both, target], out)

    def slice_static(p, inputs, out):
        whole = [b and e for b, e in zip(p.beginMasks, p.endMasks)]
        whole = [w or (not p.beginIds[i] and p.endMasks[i]) for i, w in enumerate(whole)]
        cut = [i for i, w in enumerate(whole) if not w and i > 0]
        assert len(cut) == 1 and p.endIds[cut[0]] == p.beginIds[cut[0]] + 1
        squeezed = bool(p.squeezeMasks) and p.squeezeMasks[cut[0]]
        index = np.array(p.beginIds[cut[0]] if squeezed else [p.beginIds[cut[0]]], np.int64)
        g.add("Gather", [*inputs, g.constant(index)], out, axis=cut[0])

    def crop(p, inputs, out):
        start = [e.startEdgeSize for e in p.cropAmounts.borderAmounts]
        assert not any(e.endEdgeSize for e in p.cropAmounts.borderAmounts)
        ints = lambda v: g.constant(np.array(v, np.int64))
        g.add("Slice", [*inputs, ints(start), ints([2**31 - 1] * 2), ints([2, 3])], out)

    layers = {
        "convolution": convolution,
        "activation": activation,
        "multiply": arithmetic("Mul"),
        "add": arithmetic("Add"),
        "greaterThan": compared("Greater"),
        "lessThan": compared("Less"),
        "whereBroadcastable": where,
        "round": lambda p, i, o: g.add("Round", i, o),
        "floor": lambda p, i, o: g.add("Floor", i, o),
        "ceil": lambda p, i, o: g.add("Ceil", i, o),
        "clip": lambda p, i, o: g.add("Clip", [*i, g.number(p.minVal), g.number(p.maxVal)], o),
        "concat": lambda p, i, o: g.add("Concat", i, o, axis=1),
        "concatND": concat_nd,
        "loadConstantND": lambda p, i, o: g.add("Identity", [g.weights(p.data, list(p.shape))], o),
        "padding": padding,
        "upsample": upsample,
        "batchedMatmul": lambda p, i, o: g.add("MatMul", i, o),
        "reshapeStatic": lambda p, i, o: g.add("Reshape", [*i, g.constant(np.array(p.targetShape, np.int64))], o),
        "sliceStatic": slice_static,
        "crop": crop,
    }
    for layer in net.layers:
        kind = layer.WhichOneof("layer")
        layers[kind](getattr(layer, kind), list(layer.input), layer.output[0])

    # The batch size is always 1 but left open: with every size known, ONNX Runtime keeps the first
    # layers' memory for the last ones, and MI-GAN takes 170 MB more.
    ports = lambda items: [
        helper.make_tensor_value_info(i.name, FLOAT, [None, *(list(i.type.multiArrayType.shape) or [1, 3, 512, 512])[1:]])
        for i in items
    ]
    graph = helper.make_graph(g.nodes, "clean", ports(model.description.input), ports(model.description.output), g.constants)
    made = helper.make_model(graph, opset_imports=[helper.make_opsetid("", 17)], ir_version=8)
    checker.check_model(made)
    return made


if __name__ == "__main__":
    source = Model_pb2.Model()
    with open(sys.argv[1], "rb") as file:
        source.ParseFromString(file.read())
    save(convert(source), sys.argv[2])
