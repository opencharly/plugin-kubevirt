package kubevirt

import (
	"context"
	"strings"
	"testing"

	pb "github.com/opencharly/spec/proto"
)

// TestKindCapabilityServesItsBody covers the kind capability's authored surface: the def it names
// in `InputDef` is the one the plugin's own schema serves, so a host that reads the declaration and
// looks the def up in the served schema finds it. Without the body in this plugin's schema the
// served text carries no `#KubevirtValue`; without the `InputDef` the declaration names no def at
// all — either omission fails here.
func TestKindCapabilityServesItsBody(t *testing.T) {
	caps, err := NewMeta().Describe(context.Background(), &pb.Empty{})
	if err != nil {
		t.Fatalf("describe: %v", err)
	}

	var kindDef string
	for _, p := range caps.GetProvided() {
		if p.GetClass() == "kind" && p.GetWord() == "kubevirt" {
			kindDef = p.GetInputDef()
		}
	}
	if kindDef != "#KubevirtValue" {
		t.Fatalf("kind:kubevirt InputDef = %q, want %q", kindDef, "#KubevirtValue")
	}

	if !strings.Contains(caps.GetSchemaCue(), kindDef+":") {
		t.Fatalf("the served schema does not define %s", kindDef)
	}
	for _, sub := range []string{"#KubeVirt:", "#KubevirtSource:", "#KubevirtCPU:"} {
		if !strings.Contains(caps.GetSchemaCue(), sub) {
			t.Errorf("the served schema does not define %s", sub)
		}
	}
}
