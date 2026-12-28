"""Writing SPIR-V: types, constants and instructions, and the words of a module."""
import array
import sys

OP = {name: int(n) for n, name in (w.split(':') for w in '''
1:Undef 5:Name 10:Extension 11:ExtInstImport 12:ExtInst 14:MemoryModel 15:EntryPoint 16:ExecutionMode 17:Capability 19:TypeVoid
20:TypeBool 21:TypeInt 22:TypeFloat 23:TypeVector 25:TypeImage 26:TypeSampler 27:TypeSampledImage 28:TypeArray 29:TypeRuntimeArray
30:TypeStruct 32:TypePointer 33:TypeFunction 41:ConstantTrue 42:ConstantFalse 43:Constant 44:ConstantComposite 46:ConstantNull
50:SpecConstant 54:Function 56:FunctionEnd 59:Variable 60:ImageTexelPointer 61:Load 62:Store 65:AccessChain 71:Decorate 72:MemberDecorate
77:VectorExtractDynamic 78:VectorInsertDynamic 79:VectorShuffle 80:CompositeConstruct 81:CompositeExtract 82:CompositeInsert
86:SampledImage 87:ImageSampleImplicitLod 88:ImageSampleExplicitLod 89:ImageSampleDrefImplicitLod 90:ImageSampleDrefExplicitLod
95:ImageFetch 96:ImageGather 97:ImageDrefGather 98:ImageRead 99:ImageWrite 103:ImageQuerySizeLod 104:ImageQuerySize 105:ImageQueryLod
106:ImageQueryLevels 107:ImageQuerySamples 109:ConvertFToU 110:ConvertFToS 111:ConvertSToF 112:ConvertUToF 113:UConvert 114:SConvert
115:FConvert 117:ConvertPtrToU 120:ConvertUToPtr 124:Bitcast 126:SNegate 127:FNegate 128:IAdd 129:FAdd 130:ISub 131:FSub 132:IMul
133:FMul 134:UDiv 135:SDiv 136:FDiv 137:UMod 138:SRem 140:FRem 148:Dot 149:IAddCarry 150:ISubBorrow 151:UMulExtended 152:SMulExtended
154:Any 155:All 156:IsNan 157:IsInf 164:LogicalEqual 165:LogicalNotEqual 166:LogicalOr 167:LogicalAnd 168:LogicalNot 169:Select
170:IEqual 171:INotEqual 172:UGreaterThan 173:SGreaterThan 174:UGreaterThanEqual 175:SGreaterThanEqual 176:ULessThan 177:SLessThan
178:ULessThanEqual 179:SLessThanEqual 180:FOrdEqual 181:FUnordEqual 182:FOrdNotEqual 183:FUnordNotEqual 184:FOrdLessThan
185:FUnordLessThan 186:FOrdGreaterThan 187:FUnordGreaterThan 188:FOrdLessThanEqual 189:FUnordLessThanEqual 190:FOrdGreaterThanEqual
191:FUnordGreaterThanEqual 194:ShiftRightLogical 195:ShiftRightArithmetic 196:ShiftLeftLogical 197:BitwiseOr 198:BitwiseXor
199:BitwiseAnd 200:Not 201:BitFieldInsert 202:BitFieldSExtract 203:BitFieldUExtract 204:BitReverse 205:BitCount 207:DPdx 208:DPdy
209:Fwidth 210:DPdxFine 211:DPdyFine 224:ControlBarrier 225:MemoryBarrier 227:AtomicLoad 228:AtomicStore 229:AtomicExchange
230:AtomicCompareExchange 234:AtomicIAdd 235:AtomicISub 236:AtomicSMin 237:AtomicUMin 238:AtomicSMax 239:AtomicUMax 240:AtomicAnd
241:AtomicOr 242:AtomicXor 245:Phi 246:LoopMerge 247:SelectionMerge 248:Label 249:Branch 250:BranchConditional 251:Switch
253:Return 255:Unreachable 331:ExecutionModeId 333:GroupNonUniformElect 334:GroupNonUniformAll 335:GroupNonUniformAny
337:GroupNonUniformBroadcast 338:GroupNonUniformBroadcastFirst 339:GroupNonUniformBallot 345:GroupNonUniformShuffle
349:GroupNonUniformIAdd 350:GroupNonUniformFAdd 351:GroupNonUniformIMul 352:GroupNonUniformFMul 353:GroupNonUniformSMin
354:GroupNonUniformUMin 355:GroupNonUniformFMin 356:GroupNonUniformSMax 357:GroupNonUniformUMax 358:GroupNonUniformFMax
359:GroupNonUniformBitwiseAnd 360:GroupNonUniformBitwiseOr 361:GroupNonUniformBitwiseXor 365:GroupNonUniformQuadBroadcast
366:GroupNonUniformQuadSwap 5380:DemoteToHelperInvocation 5381:IsHelperInvocationEXT'''.split())}

GLSL = {'SClamp': 45, 'Round': 1, 'RoundEven': 2, 'Trunc': 3, 'FAbs': 4, 'SAbs': 5, 'FSign': 6, 'Floor': 8, 'Ceil': 9, 'Fract': 10, 'Sin': 13, 'Cos': 14,
        'Tan': 15, 'Asin': 16, 'Acos': 17, 'Atan': 18, 'Sinh': 19, 'Cosh': 20, 'Tanh': 21, 'Asinh': 22, 'Acosh': 23, 'Atanh': 24,
        'Atan2': 25, 'Pow': 26, 'Exp': 27, 'Log': 28, 'Exp2': 29, 'Log2': 30, 'Sqrt': 31, 'InverseSqrt': 32, 'UMin': 38, 'SMin': 39,
        'UMax': 41, 'SMax': 42, 'Fma': 50, 'FrexpStruct': 52, 'Ldexp': 53, 'FindILsb': 73, 'FindSMsb': 74, 'FindUMsb': 75, 'NMin': 79,
        'NMax': 80}

CAPABILITY = {name: int(n) for n, name in (w.split(':') for w in '''
1:Shader 2:Geometry 9:Float16 11:Int64 12:Int64Atomics 22:Int16 25:ImageGatherExtended 27:StorageImageMultisample
29:SampledImageArrayDynamicIndexing 31:StorageImageArrayDynamicIndexing 32:ClipDistance 34:ImageCubeArray 35:SampleRateShading 39:Int8
42:MinLod 43:Sampled1D 44:Image1D 45:SampledCubeArray 46:SampledBuffer 47:ImageBuffer 48:ImageMSArray 50:ImageQuery
51:DerivativeControl 55:StorageImageReadWithoutFormat 56:StorageImageWriteWithoutFormat 61:GroupNonUniform 62:GroupNonUniformVote
63:GroupNonUniformArithmetic 64:GroupNonUniformBallot 65:GroupNonUniformShuffle 68:GroupNonUniformQuad 69:ShaderLayer
70:ShaderViewportIndex 4427:DrawParameters 4433:StorageBuffer16BitAccess 4448:StorageBuffer8BitAccess 4466:SignedZeroInfNanPreserve
5013:StencilExportEXT 5284:FragmentBarycentricKHR 5301:ShaderNonUniform 5302:RuntimeDescriptorArray
5304:UniformTexelBufferArrayDynamicIndexing 5305:StorageTexelBufferArrayDynamicIndexing 5307:SampledImageArrayNonUniformIndexing
5309:StorageImageArrayNonUniformIndexing 5311:UniformTexelBufferArrayNonUniformIndexing 5312:StorageTexelBufferArrayNonUniformIndexing
5347:PhysicalStorageBufferAddresses 5379:DemoteToHelperInvocation'''.split())}

# storage classes
CONSTANT, INPUT, OUTPUT, WORKGROUP, PRIVATE, FUNCTION, PUSH, IMAGE, PHYSICAL = 0, 1, 3, 4, 6, 7, 9, 11, 5349


def string_words(s):
    b = s.encode() + b'\0'
    b += bytes(-len(b) % 4)
    return [int.from_bytes(b[i:i + 4], 'little') for i in range(0, len(b), 4)]


class Builder:
    """A module under way. Instructions go to `self.now`, a list of words."""

    def __init__(self):
        self.count = 1
        self.capabilities, self.extensions = set(), set()
        self.head, self.modes, self.names, self.decorations, self.types, self.body = [], [], [], [], [], []
        self.now = self.body
        self.interned = {}
        self.known = {}                 # ids of constants -> (type id, int)
        self.interface = []
        self.glsl = self.id()

    def id(self):
        self.count += 1
        return self.count - 1

    def need(self, *names):
        self.capabilities.update(names)

    @staticmethod
    def write(where, op, *words):
        where.append((len(words) + 1) << 16 | OP[op])
        where.extend(words)

    def do(self, op, *words):
        self.now.append((len(words) + 1) << 16 | OP[op])
        self.now.extend(words)

    def make(self, op, type, *words):
        """An instruction with a result; its id."""
        i = self.count
        self.count = i + 1
        self.now.append((len(words) + 3) << 16 | OP[op])
        self.now.append(type)
        self.now.append(i)
        self.now.extend(words)
        return i

    def math(self, name, type, *args):
        return self.make('ExtInst', type, self.glsl, GLSL[name], *args)

    def once(self, op, *words, typed=False):
        """A type or constant, the same id each time."""
        key = (op,) + words
        i = self.interned.get(key)
        if i is None:
            i = self.interned[key] = self.id()
            if typed:
                self.write(self.types, op, words[0], i, *words[1:])
            else:
                self.write(self.types, op, i, *words)
        return i

    # ---- types ----

    def void(self):
        return self.once('TypeVoid')

    def bool(self):
        return self.once('TypeBool')

    def int(self, bits=32, signed=0):
        if bits != 32:
            self.need('Int%d' % bits)
        return self.once('TypeInt', bits, signed)

    def float(self, bits=32):
        if bits == 16:
            self.need('Float16')
        return self.once('TypeFloat', bits)

    def vector(self, element, n):
        return self.once('TypeVector', element, n) if n > 1 else element

    def pointer(self, storage, type):
        return self.once('TypePointer', storage, type)

    def array_of(self, type, length, stride=None):
        """`length` is an id; a stride makes a type of its own, laid out in memory."""
        key = ('array', type, length, stride)
        if key not in self.interned:
            i = self.interned[key] = self.id()
            self.write(self.types, 'TypeArray', i, type, length)
            if stride:
                self.decorate(i, 6, stride)
        return self.interned[key]

    # ---- constants ----

    def constant(self, type, value, bits=32):
        value &= (1 << bits) - 1
        words = [value & 0xffffffff] + ([value >> 32] if bits == 64 else [])
        i = self.once('Constant', type, *words, typed=True)
        self.known[i] = (type, value)
        return i

    def uint(self, value):
        return self.constant(self.int(), value)

    def ulong(self, value):
        return self.constant(self.int(64), value, 64)

    def truth(self, value):
        return self.once('ConstantTrue' if value else 'ConstantFalse', self.bool(), typed=True)

    def composite(self, type, *parts):
        return self.once('ConstantComposite', type, *parts, typed=True)

    def null(self, type):
        return self.once('ConstantNull', type, typed=True)

    def undefined(self, type):
        return self.once('Undef', type, typed=True)

    def specialized(self, number, type=None, value=0):
        """A constant given when the pipeline is made."""
        key = ('spec', number)
        if key not in self.interned:
            i = self.interned[key] = self.id()
            self.write(self.types, 'SpecConstant', type or self.int(), i, value)
            self.decorate(i, 1, number)
        return self.interned[key]

    # ---- the rest ----

    def decorate(self, id, decoration, *words):
        self.write(self.decorations, 'Decorate', id, decoration, *words)

    def variable(self, storage, type, *initial):
        """A variable outside the function."""
        i = self.id()
        self.write(self.types, 'Variable', self.pointer(storage, type), i, storage, *initial)
        self.interface.append(i)
        return i

    def module(self, model, function, name):
        out = [0x07230203, 0x00010600, 0, self.count, 0]
        for c in sorted(CAPABILITY[c] for c in self.capabilities):
            self.write(out, 'Capability', c)
        for e in sorted(self.extensions):
            self.write(out, 'Extension', *string_words(e))
        self.write(out, 'ExtInstImport', self.glsl, *string_words('GLSL.std.450'))
        self.write(out, 'MemoryModel', 5348, 1)          # PhysicalStorageBuffer64, GLSL450
        self.write(out, 'EntryPoint', model, function, *string_words(name), *self.interface)
        for part in (self.modes, self.names, self.decorations, self.types, self.body):
            out.extend(part)
        words = array.array('I', out)
        if sys.byteorder == 'big':
            words.byteswap()
        return words.tobytes()
