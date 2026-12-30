extends RefCounted
class_name FEAGIRequests
## Everything BV asks of FEAGI, by subject. Use it as [code]FeagiCore.requests.areas.get_cortical_area(id)[/code].

## Every accepted edit is reported here together with the values from before it.
var changes: GenomeChangeLog = GenomeChangeLog.new()

var genome: GenomeRequests = GenomeRequests.new() ## The brain as a whole: loading, saving, moving on after a change made elsewhere, and FEAGI's own settings.
var agents: AgentRequests = AgentRequests.new() ## Programs connected to FEAGI, such as robots and cameras, and the inputs and outputs they own.
var imports: ImportRequests = ImportRequests.new() ## Bringing a circuit in from a file, or as a copy of one that is here.
var circuits: CircuitRequests = CircuitRequests.new() ## Making, changing, moving and deleting circuits.
var ports: PortRequests = PortRequests.new() ## The inputs and outputs of circuits: which areas are ports, and keeping what BV shows of them current.
var areas: AreaRequests = AreaRequests.new() ## Reading, changing and deleting areas.
var new_areas: NewAreaRequests = NewAreaRequests.new() ## Making areas: custom, memory, input and output ones, and copies.
var neurons: NeuronRequests = NeuronRequests.new() ## Looking at single neurons, and watching the activity of areas.
var learning: LearningRequests = LearningRequests.new() ## Freezing what connections and memories learned, and starting it over.
var classifiers: ClassifierRequests = ClassifierRequests.new() ## Classifiers: an area that names what it sees, with the memories and modulators behind it.
var modulators: ModulatorRequests = ModulatorRequests.new() ## Modulators: areas whose firing changes how others learn.
var morphologies: MorphologyRequests = MorphologyRequests.new() ## Connection rules: the shapes that say which neuron connects to which.
var mappings: MappingRequests = MappingRequests.new() ## Connections between areas.
