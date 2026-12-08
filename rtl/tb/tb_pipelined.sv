// Random-vector check: pipelined lanes against the combinational dp_int / dp_pairshift
// (AG: ot_flat8 truncation + dp_int),
// with each design's latency (p2: 3 cycles from input port, p3: 4).
`timescale 1ns/1ps
module tb_pipelined;
  reg clk = 0;
  always #1 clk = ~clk;
  reg  [127:0] a, b;
  reg  [7:0]   ma, mb;
  wire [19:0] ref_i;  wire [20:0] ref_p;
  wire [19:0] i2, i3; wire [20:0] p2, p3;
  dp_int #(8) ri (.a(a), .b(b), .sum(ref_i));
  dp_pairshift rp (.qa(a), .mua(ma), .qb(b), .mub(mb), .sum(ref_p));
  wire [127:0] fa, fb; wire [19:0] ref_a, g2, g3; wire [20:0] b2, b3;
  ot_flat8 #(`RND_TRUNC) fla (.q(a), .mu(ma), .f(fa));
  ot_flat8 #(`RND_TRUNC) flb (.q(b), .mu(mb), .f(fb));
  dp_int #(8) ra (.a(fa), .b(fb), .sum(ref_a));
  reg_dp_ag_p2         ug2 (.clk(clk), .qa_in(a), .qb_in(b), .mua_in(ma), .mub_in(mb), .sum_out(g2));
  reg_dp_ag_p3         ug3 (.clk(clk), .qa_in(a), .qb_in(b), .mua_in(ma), .mub_in(mb), .sum_out(g3));
  reg_dp_pairshift_p2b ub2 (.clk(clk), .qa_in(a), .qb_in(b), .mua_in(ma), .mub_in(mb), .sum_out(b2));
  reg_dp_pairshift_p3b ub3 (.clk(clk), .qa_in(a), .qb_in(b), .mua_in(ma), .mub_in(mb), .sum_out(b3));
  reg_dp_int8_p2      ui2 (.clk(clk), .a_in(a), .b_in(b), .sum_out(i2));
  reg_dp_int8_p3      ui3 (.clk(clk), .a_in(a), .b_in(b), .sum_out(i3));
  reg_dp_pairshift_p2 up2 (.clk(clk), .qa_in(a), .qb_in(b), .mua_in(ma), .mub_in(mb), .sum_out(p2));
  reg_dp_pairshift_p3 up3 (.clk(clk), .qa_in(a), .qb_in(b), .mua_in(ma), .mub_in(mb), .sum_out(p3));
  reg [19:0] hi [0:7]; reg [20:0] hp [0:7]; reg [19:0] ha [0:7];
  integer n, k, err = 0, N = 200000;
  initial begin
    for (n = 0; n < N; n = n + 1) begin
      // mix of random codes and corner values (-128, 127, 0)
      for (k = 0; k < 16; k = k + 1) begin
        case ($urandom % 8)
          0: a[8*k +: 8] = 8'h80; 1: a[8*k +: 8] = 8'h7f; 2: a[8*k +: 8] = 0;
          default: a[8*k +: 8] = $urandom;
        endcase
        case ($urandom % 8)
          0: b[8*k +: 8] = 8'h80; 1: b[8*k +: 8] = 8'h7f; 2: b[8*k +: 8] = 0;
          default: b[8*k +: 8] = $urandom;
        endcase
      end
      ma = $urandom; mb = $urandom;
      if (n % 1000 == 0) begin a = {16{8'h80}}; b = {16{8'h80}}; ma = 0; mb = 0; end
      #0.5;
      for (k = 7; k > 0; k = k - 1) begin hi[k] = hi[k-1]; hp[k] = hp[k-1]; ha[k] = ha[k-1]; end
      hi[0] = ref_i; hp[0] = ref_p; ha[0] = ref_a;
      @(posedge clk); #0.1;
      if (n >= 4) begin
        if (i2 !== hi[2]) begin err = err + 1; if (err < 5) $display("int8_p2 n=%0d got %h exp %h", n, i2, hi[2]); end
        if (i3 !== hi[3]) begin err = err + 1; if (err < 5) $display("int8_p3 n=%0d got %h exp %h", n, i3, hi[3]); end
        if (p2 !== hp[2]) begin err = err + 1; if (err < 5) $display("pair_p2 n=%0d got %h exp %h", n, p2, hp[2]); end
        if (p3 !== hp[3]) begin err = err + 1; if (err < 5) $display("pair_p3 n=%0d got %h exp %h", n, p3, hp[3]); end
        if (g2 !== ha[2]) begin err = err + 1; if (err < 5) $display("ag_p2 n=%0d got %h exp %h", n, g2, ha[2]); end
        if (g3 !== ha[3]) begin err = err + 1; if (err < 5) $display("ag_p3 n=%0d got %h exp %h", n, g3, ha[3]); end
        if (b2 !== hp[2]) begin err = err + 1; if (err < 5) $display("pair_p2b n=%0d got %h exp %h", n, b2, hp[2]); end
        if (b3 !== hp[3]) begin err = err + 1; if (err < 5) $display("pair_p3b n=%0d got %h exp %h", n, b3, hp[3]); end
      end
    end
    $display("%0d vectors, %0d mismatches", N, err);
    $finish;
  end
endmodule
