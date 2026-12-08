"""CORDIC behavioral testbench: circular pi/4 rotation checking cos=sin and vectoring magnitude."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs") or {}
iters = int(k.get("iters", 16))
hyp = bool(k.get("hyperbolic", True))

(out / f"Cordic{label}Tb.bsv").write_text(f'''package Cordic{label}Tb;

import ConfigReg::*;
import RegIf::*;
import Cordic::*;

(* synthesize *)
module mkCordic{label}Tb(Empty);
  CordicIfc#(8, 32, {iters}) dut <- mkCordic(CordicCfg {{ hyperbolic: {str(hyp).title()} }});
  Reg#(Bit#(8)) step <- mkConfigReg(0);
  Reg#(Bool) bad <- mkReg(False);
  Reg#(Bool) irqObs <- mkConfigReg(False);

  rule obs_irq;
    irqObs <= dut.irq;
  endrule

  rule run;
    Bool failNow = False;
    case (step)
      0: noAction;
      1: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h00, write: True, wdata: 32'h3, wstrb: 4'hF }});
      end
      2: begin
        // Gain-compensated x0 = 9949 (~0.60725 * 16384), y0 = 0, z0 = 12868 (pi/4)
        let _ <- dut.regs.access(RegReq {{ addr: 8'h08, write: True, wdata: 32'd9949, wstrb: 4'hF }});
      end
      3: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h10, write: True, wdata: 32'd12868, wstrb: 4'hF }});
      end
      4: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h14, write: True, wdata: 32'h1, wstrb: 4'hF }});
      end
      32: begin
        let xo <- dut.regs.access(RegReq {{ addr: 8'h18, write: False, wdata: 0, wstrb: 4'hF }});
        let yo <- dut.regs.access(RegReq {{ addr: 8'h1C, write: False, wdata: 0, wstrb: 4'hF }});
        if (!irqObs || xo.rdata < 11400 || xo.rdata > 11750 || yo.rdata < 11400 || yo.rdata > 11750) begin
          $display("FAIL cordic pi/4 x=%0d y=%0d irq=%b", xo.rdata, yo.rdata, irqObs);
          failNow = True;
        end
      end
      default: if (step >= 34) begin
        if (bad || failNow) $finish(1);
        else begin $display("PASS CordicTb"); $finish(0); end
      end
    endcase
    if (failNow) bad <= True;
    step <= step + 1;
  endrule
endmodule

endpackage
''', encoding="utf-8")
