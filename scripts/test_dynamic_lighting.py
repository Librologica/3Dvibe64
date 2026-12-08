"""Host contract and integration guards for the optional lighting profile."""
import copy
from pathlib import Path
import sys

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"work"))
from dynamic_light import prepare


def main():
    scene={"axisConvention":"world-z-up","objects":[{"mesh":"geometry"}],
           "dynamicLighting":{"position":[-16,3,20],"endPosition":[16,3,20]}}
    data=prepare(scene)
    assert data["path"][0]==[-16,20,3] and data["path"][32]==[16,20,3]
    assert len(data["path"])==64 and data["path"][-1]==[-15,20,3]
    assert not data["shadows"] and not data["spot"] and not data["volume"]
    for fields in ({"shadows":True},{"volumetric":True},{"spot":{"halfAngle":25}},
                   {"shadows":True,"volumetric":True,"spot":{"halfAngle":55}}):
        test=copy.deepcopy(scene)
        test["dynamicLighting"].update(fields)
        cfg=prepare(test)
        assert cfg["spot"]==("spot" in fields)
        assert cfg["shadows"]==fields.get("shadows",False)
        assert cfg["volume"]==fields.get("volumetric",False)
    for invalid in ({"volumetric":"off"}, {"position":[64,0,0]}, {"spot":{"direction":[0,0,0]}},
                    {"spot":{"attach":"camera"}}, {"casters":[1]}, {"shadows":True,"casters":[0,0]},
                    {"fadeGroups":[{"faces":[0],"origin":[0,0,0]},
                                   {"faces":[0],"origin":[0,0,0]}]}):
        test=copy.deepcopy(scene)
        test["dynamicLighting"].update(invalid)
        try:
            prepare(test)
        except ValueError as exc:
            assert str(exc).startswith("DYNAMIC_LIGHTING:")
        else:
            raise AssertionError(invalid)
    print("Dynamic lighting contract passed")


if __name__=="__main__":
    main()
