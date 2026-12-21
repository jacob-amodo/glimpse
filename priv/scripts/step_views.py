"""Projects a STEP part into drawing views for the drawing glimpse.

Usage: step_views.py IN.step

Reads the STEP with OpenCASCADE (the cadquery-ocp wheel, in millimetres) and
runs polygonal hidden-line removal for the third-angle views of an Amodo
manufacture drawing: front, top and right, plus an isometric (Z up, the front
view looks along +Y). Prints one JSON object:

    {"views": {"front": {"visible": [[x0, y0, x1, y1, ...], ...],
                         "hidden": [...]}, "top": ..., "right": ..., "iso": ...}}

Each polyline is flat x, y pairs in mm on the view's screen axes (x right,
y up). Placed with top above front and right to the right of front, the
views line up in true third-angle position. Errors go to stderr, exit 1.
"""

import json
import sys

from OCP.Bnd import Bnd_Box
from OCP.BRepAdaptor import BRepAdaptor_Curve
from OCP.BRepBndLib import BRepBndLib
from OCP.BRepMesh import BRepMesh_IncrementalMesh
from OCP.BRepTools import BRepTools
from OCP.GCPnts import GCPnts_QuasiUniformDeflection
from OCP.GeomAbs import GeomAbs_Line
from OCP.gp import gp_Ax2, gp_Dir, gp_Pnt
from OCP.HLRAlgo import HLRAlgo_Projector
from OCP.HLRBRep import HLRBRep_PolyAlgo, HLRBRep_PolyHLRToShape
from OCP.IFSelect import IFSelect_RetDone
from OCP.STEPControl import STEPControl_Reader
from OCP.TopAbs import TopAbs_EDGE
from OCP.TopExp import TopExp_Explorer
from OCP.TopoDS import TopoDS

_S3 = 3**-0.5
_S2 = 2**-0.5

# name -> (direction toward the viewer, screen right); screen up is d x right.
VIEWS = {
    "front": ((0, -1, 0), (1, 0, 0)),
    "top": ((0, 0, 1), (1, 0, 0)),
    "right": ((1, 0, 0), (0, 1, 0)),
    "iso": ((_S3, -_S3, _S3), (_S2, _S2, 0)),
}


def polylines(compound, deflection: float) -> list[list[float]]:
    """Edges of an HLR result compound as flat [x, y, ...] polylines."""
    out: list[list[float]] = []
    if compound is None or compound.IsNull():
        return out
    explorer = TopExp_Explorer(compound, TopAbs_EDGE)
    while explorer.More():
        curve = BRepAdaptor_Curve(TopoDS.Edge(explorer.Current()))
        first, last = curve.FirstParameter(), curve.LastParameter()
        if curve.GetType() == GeomAbs_Line:
            points = [curve.Value(first), curve.Value(last)]
        else:
            sampler = GCPnts_QuasiUniformDeflection(curve, deflection, first, last)
            points = [sampler.Value(i) for i in range(1, sampler.NbPoints() + 1)] if sampler.IsDone() else []
        if len(points) >= 2:
            out.append([round(c, 3) for p in points for c in (p.X(), p.Y())])
        explorer.Next()
    return out


def project(shape, direction, right, deflection: float) -> dict:
    algo = HLRBRep_PolyAlgo()
    algo.Load(shape)
    algo.Projector(HLRAlgo_Projector(gp_Ax2(gp_Pnt(0, 0, 0), gp_Dir(*direction), gp_Dir(*right))))
    algo.Update()
    hlr = HLRBRep_PolyHLRToShape()
    hlr.Update(algo)
    # Sharp edges, tangent (smooth) edges and outlines, as the drawing skill's
    # views have them.
    visible = [hlr.VCompound(), hlr.Rg1LineVCompound(), hlr.OutLineVCompound()]
    return {
        "visible": [line for c in visible for line in polylines(c, deflection)],
        "hidden": polylines(hlr.HCompound(), deflection) + polylines(hlr.OutLineHCompound(), deflection),
    }


def main(source: str) -> None:
    reader = STEPControl_Reader()
    if reader.ReadFile(source) != IFSelect_RetDone:
        sys.exit(f"cannot read STEP file {source}")
    reader.TransferRoots()
    shape = reader.OneShape()
    if shape.IsNull():
        sys.exit(f"no shapes in {source}")

    box = Bnd_Box()
    BRepBndLib.Add_s(shape, box)
    size_mm = max(box.CornerMin().Distance(box.CornerMax()), 1e-3)
    # Polygonal HLR: exact HLR (HLRBRep_Algo) crashes on real parts, and the
    # silhouette follows this mesh, so mesh finely.
    BRepTools.Clean_s(shape)
    BRepMesh_IncrementalMesh(shape, size_mm * 0.0002, False, 0.1, True)
    views = {name: project(shape, d, x, size_mm * 0.0005) for name, (d, x) in VIEWS.items()}
    print(json.dumps({"views": views}, separators=(",", ":")))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
