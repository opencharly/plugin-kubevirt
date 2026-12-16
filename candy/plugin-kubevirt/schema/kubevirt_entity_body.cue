// schema/kubevirt_entity_body.cue — the `kind: kubevirt` ENTITY body, owned by the plugin that
// SERVES the kind (D-PLUG-1: the declared word and the shape it reads are one owner).
//
// This plugin's `kind: kubevirt` capability declares the gate def (`plugin.go`:
// `InputDef: "#KubevirtValue"`), so the host resolves it from that DECLARATION and reads it out of
// the schema composed from the base and every served plugin unit.
//
// The body cites the contract as `schema.#…` (`#DistroID`, `#Step`, `#VmBoxMetadata`,
// `#VmCloudInit`, `#VmSize`, `#VmSource`); the deep cross-rules CUE cannot express (exactly-one
// boot arm, GPU resource_name XOR device_name, instancetype XOR explicit cpu/memory) are enforced
// by this plugin's own OpValidate arm in provider.go.

#KubeVirt: {
	// cluster — a kind:kubernetes cluster template name (the SAME cluster model the
	// Kubernetes deploy substrate uses). kube_context pins a concrete kubeconfig
	// context directly, bypassing the template lookup.
	cluster?:     string & !=""
	kube_context?: string @go(KubeContext)
	namespace?:   string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	storage_class?: string @go(StorageClass)
	description?:   string
	plan?: [...schema.#Step]

	// source — the boot medium. Exactly one arm (enforced in OpValidate).
	source: #KubevirtSource @go(Source,type=KubevirtSource)

	// distro / ssh_user — the GUEST identity of the boot medium: the same pair
	// schema.#VmBoxMetadata carries for a containerDisk's OCI label (same Go field names,
	// one vocabulary). A `container_disk` source reads them from the VM box's
	// labels (deploykit.VmCapabilitiesFromLabels); every OTHER arm (data_volume /
	// pvc / clone) is a bare disk with no metadata to read, so it MUST declare them
	// here. An explicit value always wins over box metadata.
	//
	// Both are plain `string`, deliberately, exactly as schema.#VmBoxMetadata.distro is:
	// the schema.#DistroID vocabulary def is `@go(-)` (it generates no Go type), so a field
	// that references it emits an undefined Go identifier. The id is validated
	// against schema.#DistroID — and required for every non-containerDisk arm — by
	// candy/plugin-kubevirt's OpValidate, beside the exactly-one-boot-arm and
	// GPU/instancetype XOR rules this file's header documents as its home.
	distro?:   string @go(Distro)
	ssh_user?: string @go(SSHUser)

	// --- domain shape ---
	memory?: schema.#VmSize @go(Memory)
	cpu?:    #KubevirtCPU @go(CPU,optional=nillable)
	machine?: "q35" | "pc-i440fx" | "" @go(Machine)
	firmware?: #KubevirtFirmware @go(Firmware,optional=nillable)
	devices?:  #KubevirtDevices  @go(Devices,optional=nillable)

	// gpus — KubeVirt host-device passthrough. Each entry names EITHER a cluster
	// device-plugin resource (resource_name: "nvidia.com/gpu") XOR a specific host
	// device (device_name), enforced in OpValidate. Maps requires_exclusive: to
	// KubeVirt's spec.domain.devices.gpus — the cluster device plugin owns the
	// physical card (no host arbiter involvement, unlike the vm substrate).
	gpus?: [...#KubevirtGPU] @go(GPUs)

	cloud_init?: schema.#VmCloudInit @go(CloudInit,optional=nillable)
	network?:    #KubevirtNetwork @go(Network,optional=nillable)

	instancetype?: string
	preference?:   string

	run_strategy?:      *"Always" | or(_runStrategyWord) @go(RunStrategy)
	eviction_strategy?: or(_evictionStrategyWord)  @go(EvictionStrategy)
	termination_grace_period_seconds?: int & >=0 @go(TerminationGracePeriodSeconds,type=int)

	node_selector?: {[string]: string} @go(NodeSelector)
	// affinity — a raw Kubernetes Affinity object; genuine passthrough.
	affinity?: {...}
	migration?: #KubevirtMigration @go(Migration,optional=nillable)
	snapshot?:  [...#KubevirtSnapshot] @go(Snapshots)
} @go(-)

// 4-way discriminated union on source.kind; each arm pins kind, requires its
// fields, forbids cross-branch fields via _|_, and is CLOSED.
#KubevirtSource:
	{
		kind: "container_disk"
		// image is an OCI image whose layers carry the disk — a charly VM box
		// (its ai.opencharly.* labels carry the VM metadata contract) or any
		// KubeVirt containerDisk image.
		image: string & !=""
		pull_policy?: or(_kubevirtSourcePullPolicyWord) @go(PullPolicy)
		pull_secret?: string @go(PullSecret)
		// disk_path_in_image points KubeVirt at the disk's location INSIDE the image
		// when it is NOT the scanned default (/disk/disk.img) — e.g. a charly VM box
		// whose emission places the disk at /disk.qcow2. Renders the VMI
		// `containerDisk.path`. Empty → KubeVirt scans /disk (the /disk/disk.img
		// contract).
		disk_path_in_image?: string @go(DiskPathInImage)
		data_volume?: _|_
		pvc?:         _|_
		clone?:       _|_
		size?:        _|_
	} | {
		kind: "data_volume"
		// source — the CDI import source (http/registry/pvc/blank). Typed-open:
		// the CDI DataVolume source vocabulary is CDI's business.
		data_volume: {[string]: _}
		size: string & !=""
		storage_class?: string @go(StorageClass)
		content_type?: or(_contentTypeWord) @go(ContentType)
		image?: _|_
		pull_policy?: _|_
		pull_secret?: _|_
		pvc?: _|_
		clone?: _|_
	} | {
		kind: "pvc"
		pvc: string & !=""
		image?: _|_
		pull_policy?: _|_
		pull_secret?: _|_
		data_volume?: _|_
		size?: _|_
		clone?: _|_
	} | {
		kind: "clone"
		// clone — create a DataVolume as a clone of an existing VM/DataVolume.
		clone: { from: string & !="" }
		size?: string
		storage_class?: string @go(StorageClass)
		image?: _|_
		pull_policy?: _|_
		pull_secret?: _|_
		data_volume?: _|_
		pvc?: _|_
	} @go(-) // gengotypes: hand KubevirtSource (spec/union_types.go) — flat discriminated struct

#KubevirtCPU: {
	cores?:   int & >=1 @go(,type=int)
	sockets?: int & >=1 @go(,type=int)
	threads?: int & >=1 @go(,type=int)
	model?:   string @go(Model)
	dedicated_cpu_placement?: bool @go(DedicatedCPUPlacement)
} @go(-)

#KubevirtFirmware: {
	// bootloader selects BIOS or UEFI. Required-with-default so the efi-secure
	// cross-rule below can reference it (an optional field errors when absent).
	bootloader: *"bios" | "efi" @go(Bootloader)
	efi_secure_boot?: bool @go(EFISecureBoot)
	// Secure Boot needs UEFI.
	if efi_secure_boot == true {
		bootloader: "efi"
	}
} @go(-)

#KubevirtDevices: {
	// autoattach_* mirror the KubeVirt autoattach toggles.
	autoattach_pod_interface?: bool @go(AutoattachPodInterface)
	autoattach_graphics_device?: bool @go(AutoattachGraphicsDevice)
	autoattach_serial_console?: bool @go(AutoattachSerialConsole)
	// rng adds a virtio-rng device (entropy for a cloud-init guest).
	rng?: bool
	// disks/filesystems are the extra (non-boot) volumes, typed-open passthrough.
	disks?: [...{[string]: _}]
	// host_devices is KubeVirt host-device passthrough (spec.domain.devices.hostDevices).
	// It is the ONLY way a guest gets its own /dev/kvm, which is what nested virtualisation
	// needs; a CPU feature alone is not enough. The device vocabulary belongs to the
	// cluster's device plugin — on quant-dev it advertises `devices.kubevirt.io/kvm`, so the
	// entry is `{device_name: "kvm", name: "kvm"}`.
	host_devices?: [...#KubevirtHostDevice]
	inputs?: [...#KubevirtInput]
	watchdog?: #KubevirtWatchdog @go(Watchdog,optional=nillable)
} @go(-)

#KubevirtInput: {
	type: or(_kubevirtInputTypeWord)
	bus?: or(_busWord)
} @go(-)

#KubevirtHostDevice: {
	// device_name is the resource the cluster's device plugin advertises, without its
	// `devices.kubevirt.io/` prefix — `kvm`, `nvidia.com/gpu`, …
	device_name: string
	// name is the device's label inside the guest; KubeVirt defaults it to device_name.
	name?: string
} @go(-)

#KubevirtWatchdog: {
	model: or(_kubevirtWatchdogModelWord)
	action?: or(_kubevirtWatchdogActionWord)
} @go(-)

#KubevirtGPU: {
	resource_name?: string & !="" @go(ResourceName)
	device_name?:   string & !="" @go(DeviceName)
} @go(-)

#KubevirtNetwork: {
	// pod is the default KubeVirt network (a masquerade interface over the pod net).
	interface?: *"masquerade" | or(_interfaceWord) @go(Interface)
	model?:     *"virtio" | or(_kubevirtNetworkModelWord) @go(Model)
	// ports declare named ports on the interface (informational for a Service).
	ports?: [...#KubevirtPort]
} @go(-)

#KubevirtPort: {
	name?: string
	port:  int & >=1 & <=65535 @go(,type=int)
	protocol?: *"TCP" | "UDP" @go(Protocol)
} @go(-)

#KubevirtMigration: {
	allow_auto_converge?: bool   @go(AllowAutoConverge)
	allow_post_copy?:     bool   @go(AllowPostCopy)
	bandwidth_per_migration?: string @go(BandwidthPerMigration)
	completion_timeout_seconds?: int @go(CompletionTimeoutSeconds,type=int)
} @go(-)

#KubevirtSnapshot: {
	name: string & !=""
	description?: string
	// snapshot_class names the VolumeSnapshotClass; empty → the cluster default.
	snapshot_class?: string @go(SnapshotClass)
} @go(-)

// --- vocabulary tables (S3) --------------------------------------------------
// Every closed set of words is a table keyed by word, `<x>Word` is derived from it,
// and the enum an author meets is `or(<x>Word)` — so the table and the enum cannot
// disagree and a new word is ONE row here. `@vocab` names the owner (§3.1): these sets are
// compiled into this plugin's module, so the owner is `plugin-kubevirt`.
//
// Each table is named after its word when that name is unique in the schema, and
// `<definition><Field>` when it is not; the comment above it names its site.

// #KubeVirt.run_strategy
_runStrategy: {
	"Always": {}
	"Halted": {}
	"Manual": {}
	"RerunOnFailure": {}
	"Once": {}
} @vocab(plugin-kubevirt)
_runStrategyWord: [for w, _ in _runStrategy {w}]
// #KubeVirt.eviction_strategy
_evictionStrategy: {
	"None": {}
	"LiveMigrate": {}
	"LiveMigrateIfPossible": {}
	"External": {}
} @vocab(plugin-kubevirt)
_evictionStrategyWord: [for w, _ in _evictionStrategy {w}]
// #KubevirtSource.pull_policy
_kubevirtSourcePullPolicy: {"Always": {}, "IfNotPresent": {}, "Never": {}} @vocab(plugin-kubevirt)
_kubevirtSourcePullPolicyWord: [for w, _ in _kubevirtSourcePullPolicy {w}]
// #KubevirtSource.content_type
_contentType: {kubevirt: {}, archive: {}} @vocab(plugin-kubevirt)
_contentTypeWord: [for w, _ in _contentType {w}]
// #KubevirtInput.type
_kubevirtInputType: {tablet: {}, mouse: {}, keyboard: {}} @vocab(plugin-kubevirt)
_kubevirtInputTypeWord: [for w, _ in _kubevirtInputType {w}]
// #KubevirtInput.bus
_bus: {virtio: {}, usb: {}, ps2: {}} @vocab(plugin-kubevirt)
_busWord: [for w, _ in _bus {w}]
// #KubevirtWatchdog.model
_kubevirtWatchdogModel: {i6300esb: {}, diag288: {}} @vocab(plugin-kubevirt)
_kubevirtWatchdogModelWord: [for w, _ in _kubevirtWatchdogModel {w}]
// #KubevirtWatchdog.action
_kubevirtWatchdogAction: {poweroff: {}, reset: {}, shutdown: {}} @vocab(plugin-kubevirt)
_kubevirtWatchdogActionWord: [for w, _ in _kubevirtWatchdogAction {w}]
// #KubevirtNetwork.interface
_interface: {masquerade: {}, bridge: {}, pod: {}} @vocab(plugin-kubevirt)
_interfaceWord: [for w, _ in _interface {w}]
// #KubevirtNetwork.model
_kubevirtNetworkModel: {virtio: {}, e1000: {}, rtl8139: {}} @vocab(plugin-kubevirt)
_kubevirtNetworkModelWord: [for w, _ in _kubevirtNetworkModel {w}]

// #KubevirtValue — the host-side value gate def for the `kubevirt` kind (the `#PodValue` /
// `#LocalValue` analogue). @go(-): the plugin keeps no typed Go body for it; a consumer that
// needs the full authored shape decodes the opaque body into its own view.
#KubevirtValue: (#KubeVirt | schema.#DeployValue) @go(-)
