package Cordic;

import ConfigReg::*;
import RegIf::*;
import CordicRegs::*;

typedef struct {
  Bool hyperbolic;
} CordicCfg;

interface CordicIfc#(numeric type aw, numeric type dw, numeric type iters);
  interface RegIf#(aw, dw) regs;
  (* always_ready *) method Bool irq;
endinterface

function Int#(32) atanQ14(Bit#(5) i);
  // Q2.14: 16384 = 1.0 rad; pi/4 = 12868
  case (i)
    5'd0: return 12868; 5'd1: return 7596;  5'd2: return 4014;  5'd3: return 2037;
    5'd4: return 1023;  5'd5: return 512;   5'd6: return 256;   5'd7: return 128;
    5'd8: return 64;    5'd9: return 32;    5'd10: return 16;   5'd11: return 8;
    5'd12: return 4;    5'd13: return 2;    5'd14: return 1;    default: return 0;
  endcase
endfunction

function Int#(32) atanhQ14(Bit#(5) i);
  // 1..15 hyperbolic angles scaled Q2.14
  case (i)
    5'd0: return 9000; 5'd1: return 4185; 5'd2: return 2059; 5'd3: return 1025;
    5'd4: return 512;  5'd5: return 256;  5'd6: return 128;  5'd7: return 64;
    5'd8: return 32;   5'd9: return 16;   5'd10: return 8;   5'd11: return 4;
    default: return 1;
  endcase
endfunction

module mkCordic#(CordicCfg cfg)(CordicIfc#(aw, dw, iters))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw), Add#(_w0, 32, dw));

  CordicRegsIfc#(aw, dw) r <- mkCordicRegs;

  Integer nIters = valueOf(iters);
  Reg#(Int#(32)) xr     <- mkConfigReg(0);
  Reg#(Int#(32)) yr     <- mkConfigReg(0);
  Reg#(Int#(32)) zr     <- mkConfigReg(0);
  Reg#(Bit#(5))  stIdxR <- mkConfigReg(0);
  Reg#(Bool)     busyR  <- mkConfigReg(False);
  Reg#(Bool)     doneR  <- mkConfigReg(False);

  Reg#(Bool)     goP[2] <- mkCReg(2, False);

  (* no_implicit_conditions, fire_when_enabled *)
  rule drive_regs;
    Bit#(16) ni16 = fromInteger(nIters);
    r.arch_id_in(32'h0600_0070);
    r.cap_in({ 15'b0, pack(cfg.hyperbolic), ni16 });
    r.version_in(32'h0001_0000);
    r.x_out_in(pack(xr));
    r.y_out_in(pack(yr));
    r.z_out_in(pack(zr));
    r.sts_in({ 30'b0, pack(doneR), pack(busyR) });
  endrule

  rule step_cordic;
    if (busyR) begin
      Bool isHyp = cfg.hyperbolic && (r.mode[1] == 1'b1);
      Bool isVec = (r.mode[0] == 1'b1);
      Bit#(5) sh = isHyp ? (stIdxR + 1) : stIdxR;
      Int#(32) xSh = xr >> sh;
      Int#(32) ySh = yr >> sh;
      Int#(32) ang = isHyp ? atanhQ14(stIdxR) : atanQ14(stIdxR);
      Bool negDir = isVec ? (yr >= 0) : (zr < 0);
      if (isHyp) begin
        xr <= negDir ? (xr - ySh) : (xr + ySh);
        yr <= negDir ? (yr - xSh) : (yr + xSh);
        zr <= negDir ? (zr + ang) : (zr - ang);
      end else begin
        xr <= negDir ? (xr + ySh) : (xr - ySh);
        yr <= negDir ? (yr - xSh) : (yr + xSh);
        zr <= negDir ? (zr + ang) : (zr - ang);
      end
      if (stIdxR + 1 >= fromInteger(nIters)) begin
        busyR <= False;
        doneR <= True;
      end else begin
        stIdxR <= stIdxR + 1;
      end
    end else if (goP[0]) begin
      goP[0] <= False;
      xr     <= unpack(r.x_in);
      yr     <= unpack(r.y_in);
      zr     <= unpack(r.z_in);
      stIdxR <= 0;
      busyR  <= True;
      doneR  <= False;
    end
  endrule

  interface RegIf regs;
    method ActionValue#(RegRsp#(dw)) access(RegReq#(aw, dw) req);
      Bit#(8) a = truncate(req.addr);
      if (req.write && a == 8'h14 && r.ctrl[0] == 1'b1) begin
        Bit#(32) v = truncate(req.wdata);
        if (v[0] == 1'b1) goP[1] <= True;
      end
      let rsp <- r.regs.access(req);
      return rsp;
    endmethod
  endinterface

  method Bool irq = doneR && (r.ctrl[1] == 1'b1);
endmodule

endpackage
