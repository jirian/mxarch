// Pipelined lanes: the INT8 baseline, the pair-sum late shift (c') and Avant-Garde
// flattening (a) split into 2 or 3 register stages, to check which designs still
// fit the INT8 lane's clock once the dot product is pipelined like a real tensor
// core. Same stage boundaries for all designs:
//   p2: [inputs] -> multiply -> [products] -> whole adder tree -> [sum]
//   p3: [inputs] -> multiply -> [products] -> reduce 16 -> 4 -> [partials] -> 4 -> 1 -> [sum]
// In (c') the pair add and the shift by 2 - mu_a - mu_b sit in the stage after the
// multipliers, as the first level of the tree. Values match dp_int / dp_pairshift.

module reg_dp_int8_p2 (
  input  wire         clk,
  input  wire [127:0] a_in, b_in,
  output reg  [19:0]  sum_out
);
  reg  [127:0] a, b;
  reg  signed [15:0] p [0:15];
  integer i;
  reg  [19:0] s;
  always @* begin
    s = 0;
    for (i = 0; i < 16; i = i + 1) s = s + {{4{p[i][15]}}, p[i]};
  end
  always @(posedge clk) begin
    a <= a_in; b <= b_in;
    for (i = 0; i < 16; i = i + 1) p[i] <= $signed(a[8*i +: 8]) * $signed(b[8*i +: 8]);
    sum_out <= s;
  end
endmodule

module reg_dp_int8_p3 (
  input  wire         clk,
  input  wire [127:0] a_in, b_in,
  output reg  [19:0]  sum_out
);
  reg  [127:0] a, b;
  reg  signed [15:0] p [0:15];
  reg  [17:0] part [0:3];
  reg  [17:0] t [0:3];
  reg  [19:0] s;
  integer i, g;
  always @* begin
    for (g = 0; g < 4; g = g + 1) begin
      t[g] = 0;
      for (i = 0; i < 4; i = i + 1) t[g] = t[g] + {{2{p[4*g+i][15]}}, p[4*g+i]};
    end
    s = 0;
    for (g = 0; g < 4; g = g + 1) s = s + {{2{part[g][17]}}, part[g]};
  end
  always @(posedge clk) begin
    a <= a_in; b <= b_in;
    for (i = 0; i < 16; i = i + 1) p[i] <= $signed(a[8*i +: 8]) * $signed(b[8*i +: 8]);
    for (g = 0; g < 4; g = g + 1) part[g] <= t[g];
    sum_out <= s;
  end
endmodule

// Shift a 17-bit pair sum left by 2 - mua - mub, sign-extended to 19 bits.
function automatic [18:0] pair_shift(input [16:0] ps, input mua, input mub);
  case ({mua, mub})
    2'b00:   pair_shift = {ps, 2'b00};
    2'b11:   pair_shift = {{2{ps[16]}}, ps};
    default: pair_shift = {ps[16], ps, 1'b0};
  endcase
endfunction

module reg_dp_pairshift_p2 (
  input  wire         clk,
  input  wire [127:0] qa_in, qb_in,
  input  wire [7:0]   mua_in, mub_in,
  output reg  [20:0]  sum_out
);
  reg  [127:0] qa, qb;
  reg  [7:0]   mua, mub, mua1, mub1;
  reg  signed [15:0] p [0:15];
  reg  [20:0] s;
  integer i, j;
  always @* begin
    s = 0;
    for (j = 0; j < 8; j = j + 1) begin : acc
      reg [18:0] term;
      term = pair_shift({p[2*j][15], p[2*j]} + {p[2*j+1][15], p[2*j+1]}, mua1[j], mub1[j]);
      s = s + {{2{term[18]}}, term};
    end
  end
  always @(posedge clk) begin
    qa <= qa_in; qb <= qb_in; mua <= mua_in; mub <= mub_in;
    for (i = 0; i < 16; i = i + 1) p[i] <= $signed(qa[8*i +: 8]) * $signed(qb[8*i +: 8]);
    mua1 <= mua; mub1 <= mub;
    sum_out <= s;
  end
endmodule

module reg_dp_pairshift_p3 (
  input  wire         clk,
  input  wire [127:0] qa_in, qb_in,
  input  wire [7:0]   mua_in, mub_in,
  output reg  [20:0]  sum_out
);
  reg  [127:0] qa, qb;
  reg  [7:0]   mua, mub, mua1, mub1;
  reg  signed [15:0] p [0:15];
  reg  [19:0] part [0:3];
  reg  [19:0] t [0:3];
  reg  [20:0] s;
  integer i, g;
  always @* begin
    for (g = 0; g < 4; g = g + 1) begin : grp
      reg [18:0] t0, t1;
      t0 = pair_shift({p[4*g][15], p[4*g]} + {p[4*g+1][15], p[4*g+1]}, mua1[2*g], mub1[2*g]);
      t1 = pair_shift({p[4*g+2][15], p[4*g+2]} + {p[4*g+3][15], p[4*g+3]}, mua1[2*g+1], mub1[2*g+1]);
      t[g] = {t0[18], t0} + {t1[18], t1};
    end
    s = 0;
    for (g = 0; g < 4; g = g + 1) s = s + {part[g][19], part[g]};
  end
  always @(posedge clk) begin
    qa <= qa_in; qb <= qb_in; mua <= mua_in; mub <= mub_in;
    for (i = 0; i < 16; i = i + 1) p[i] <= $signed(qa[8*i +: 8]) * $signed(qb[8*i +: 8]);
    mua1 <= mua; mub1 <= mub;
    for (g = 0; g < 4; g = g + 1) part[g] <= t[g];
    sum_out <= s;
  end
endmodule

// (a) Avant-Garde, best case: flattening (truncation) merged into the multiplier
// stage instead of a stage of its own, then the INT8 tree of reg_dp_int8_p2/p3.
module reg_dp_ag_p2 (
  input  wire         clk,
  input  wire [127:0] qa_in, qb_in,
  input  wire [7:0]   mua_in, mub_in,
  output reg  [19:0]  sum_out
);
  reg  [127:0] qa, qb;
  reg  [7:0]   mua, mub;
  wire [127:0] fa, fb;
  ot_flat8 #(`RND_TRUNC) ua (.q(qa), .mu(mua), .f(fa));
  ot_flat8 #(`RND_TRUNC) ub (.q(qb), .mu(mub), .f(fb));
  reg  signed [15:0] p [0:15];
  integer i;
  reg  [19:0] s;
  always @* begin
    s = 0;
    for (i = 0; i < 16; i = i + 1) s = s + {{4{p[i][15]}}, p[i]};
  end
  always @(posedge clk) begin
    qa <= qa_in; qb <= qb_in; mua <= mua_in; mub <= mub_in;
    for (i = 0; i < 16; i = i + 1) p[i] <= $signed(fa[8*i +: 8]) * $signed(fb[8*i +: 8]);
    sum_out <= s;
  end
endmodule

module reg_dp_ag_p3 (
  input  wire         clk,
  input  wire [127:0] qa_in, qb_in,
  input  wire [7:0]   mua_in, mub_in,
  output reg  [19:0]  sum_out
);
  reg  [127:0] qa, qb;
  reg  [7:0]   mua, mub;
  wire [127:0] fa, fb;
  ot_flat8 #(`RND_TRUNC) ua (.q(qa), .mu(mua), .f(fa));
  ot_flat8 #(`RND_TRUNC) ub (.q(qb), .mu(mub), .f(fb));
  reg  signed [15:0] p [0:15];
  reg  [17:0] part [0:3];
  reg  [17:0] t [0:3];
  reg  [19:0] s;
  integer i, g;
  always @* begin
    for (g = 0; g < 4; g = g + 1) begin
      t[g] = 0;
      for (i = 0; i < 4; i = i + 1) t[g] = t[g] + {{2{p[4*g+i][15]}}, p[4*g+i]};
    end
    s = 0;
    for (g = 0; g < 4; g = g + 1) s = s + {{2{part[g][17]}}, part[g]};
  end
  always @(posedge clk) begin
    qa <= qa_in; qb <= qb_in; mua <= mua_in; mub <= mub_in;
    for (i = 0; i < 16; i = i + 1) p[i] <= $signed(fa[8*i +: 8]) * $signed(fb[8*i +: 8]);
    for (g = 0; g < 4; g = g + 1) part[g] <= t[g];
    sum_out <= s;
  end
endmodule

// (c') rebalanced: the pair add moves into the multiplier stage (multiply-add per
// pair), leaving only the shift with the adder tree.
module reg_dp_pairshift_p2b (
  input  wire         clk,
  input  wire [127:0] qa_in, qb_in,
  input  wire [7:0]   mua_in, mub_in,
  output reg  [20:0]  sum_out
);
  reg  [127:0] qa, qb;
  reg  [7:0]   mua, mub, mua1, mub1;
  reg  [16:0]  ps [0:7];
  reg  [20:0]  s;
  integer j;
  always @* begin
    s = 0;
    for (j = 0; j < 8; j = j + 1) begin : acc
      reg [18:0] term;
      term = pair_shift(ps[j], mua1[j], mub1[j]);
      s = s + {{2{term[18]}}, term};
    end
  end
  always @(posedge clk) begin
    qa <= qa_in; qb <= qb_in; mua <= mua_in; mub <= mub_in;
    for (j = 0; j < 8; j = j + 1)
      ps[j] <= $signed(qa[16*j +: 8]) * $signed(qb[16*j +: 8])
             + $signed(qa[16*j + 8 +: 8]) * $signed(qb[16*j + 8 +: 8]);
    mua1 <= mua; mub1 <= mub;
    sum_out <= s;
  end
endmodule

module reg_dp_pairshift_p3b (
  input  wire         clk,
  input  wire [127:0] qa_in, qb_in,
  input  wire [7:0]   mua_in, mub_in,
  output reg  [20:0]  sum_out
);
  reg  [127:0] qa, qb;
  reg  [7:0]   mua, mub, mua1, mub1;
  reg  [16:0]  ps [0:7];
  reg  [19:0]  part [0:3];
  reg  [19:0]  t [0:3];
  reg  [20:0]  s;
  integer j, g;
  always @* begin
    for (g = 0; g < 4; g = g + 1) begin : grp
      reg [18:0] t0, t1;
      t0 = pair_shift(ps[2*g],   mua1[2*g],   mub1[2*g]);
      t1 = pair_shift(ps[2*g+1], mua1[2*g+1], mub1[2*g+1]);
      t[g] = {t0[18], t0} + {t1[18], t1};
    end
    s = 0;
    for (g = 0; g < 4; g = g + 1) s = s + {part[g][19], part[g]};
  end
  always @(posedge clk) begin
    qa <= qa_in; qb <= qb_in; mua <= mua_in; mub <= mub_in;
    for (j = 0; j < 8; j = j + 1)
      ps[j] <= $signed(qa[16*j +: 8]) * $signed(qb[16*j +: 8])
             + $signed(qa[16*j + 8 +: 8]) * $signed(qb[16*j + 8 +: 8]);
    mua1 <= mua; mub1 <= mub;
    for (g = 0; g < 4; g = g + 1) part[g] <= t[g];
    sum_out <= s;
  end
endmodule
