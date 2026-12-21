"""Meshes a STEP file into a binary STL for the model glimpse.

Usage: step_mesh.py IN.step OUT.stl

Reads the STEP with OpenCASCADE (the cadquery-ocp wheel, in millimetres),
triangulates it finely enough that curves look smooth (deflection 0.05 % of
the part's size), writes OUT.stl and prints one JSON line:
{"solids": N, "volume": mm3, "area": mm2}, exact from the solid model.
Errors go to stderr with exit status 1.
"""

import json
import sys

from OCP.Bnd import Bnd_Box
from OCP.BRepBndLib import BRepBndLib
from OCP.BRepGProp import BRepGProp
from OCP.BRepMesh import BRepMesh_IncrementalMesh
from OCP.GProp import GProp_GProps
from OCP.IFSelect import IFSelect_RetDone
from OCP.STEPControl import STEPControl_Reader
from OCP.StlAPI import StlAPI_Writer
from OCP.TopAbs import TopAbs_SOLID
from OCP.TopExp import TopExp_Explorer


def main(source: str, target: str) -> None:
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
    BRepMesh_IncrementalMesh(shape, size_mm * 0.0005, False, 0.2, True)

    writer = StlAPI_Writer()
    writer.ASCIIMode = False
    if not writer.Write(shape, target):
        sys.exit(f"cannot write {target}")

    solids = 0
    explorer = TopExp_Explorer(shape, TopAbs_SOLID)
    while explorer.More():
        solids += 1
        explorer.Next()
    volume, area = GProp_GProps(), GProp_GProps()
    BRepGProp.VolumeProperties_s(shape, volume)
    BRepGProp.SurfaceProperties_s(shape, area)
    print(json.dumps({"solids": solids, "volume": volume.Mass(), "area": area.Mass()}))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
