module float_16_multiplicator (
	input logic [15:0] a,
	input logic [15:0] b,

	output logic [15:0] c,
	output logic N,	// число может стать нулём при умножении на ноль
	output logic V		// экспонента может переполниться при умножении
	
);
	/*--- З Н А К ---*/
	logic sign;
	assign sign = a[15] ^ b[15]; // где 1 это -, а 0 это +. ++ и -- дают 0
	
	/*--- Э К С П О Н Е Н Т А ---*/
	logic V_1; // переполнение экспонент при сложении
	logic V_2; // переполнение экспонент при нормализации
 	logic [4:0] exp_a;
	logic [4:0] exp_b;
	logic [4:0] exp_c; // почти итоговая экспонента (до нормализации)

	assign exp_a = a[14:10];
	assign exp_b = b[14:10];
	
	// тут нам надо сложить exp_a + exp_b и вычесть 5'd15 потому что стоит
	// помнить, что у нас экспоненты смещены. В мире вещественных чсел есть
	//  две бесконе
	// чности: бесконечность числовой прямой и бесконечность чисел от 0 до
	// 1, именно для представления вторых у нас и существует смещение на
	// 15 экспоненты
	
	logic [5:0] exp_wide;	// расширенная экспонента
	logic [5:0] exp_sub; 	// с уже вычтенным смещением
	
	// сначала складываем их между собой
	exp_subtractor_6bit exp_adder_6_bit(
		.a({1'b0, exp_a}),
		.b({1'b0, exp_b}),
		.sub_op(1'b0),
		.diff(exp_wide),
		.c_out()
	);
	
	// затем вычитаем 15
	exp_subtractor_6bit exp_subtr_6_bit(
		.a(exp_wide),
		.b(6'd15),
		.sub_op(1'b1),
		.diff(exp_sub),
		.c_out()
	);
	
	assign V_1 = exp_sub[5]; // если экспонента так и осталась расширенной, значит переполнение
	assign exp_c = exp_sub[4:0];
	
	/*--- М А Н Т И С С А ---*/	
	logic [10:0] full_mnt_a;
	logic [10:0] full_mnt_b;
	logic [9:0] mantissa_c;
	
	assign full_mnt_a = {1'b1, a[9:0]};
	assign full_mnt_b = {1'b1, b[9:0]};

	// экспоненты сложили, теперь ппришло время умножить мантиссы
	// вычислим 11 частичных произведений и сложим их между собой
	// просто умножаем а на каждый бит б через И
	
	logic [20:0] partial_products [10:0];
	genvar i;
	generate
		for (i = 0; i < 11; i++) begin: pp_calc
			assign partial_products[i] = { {(10-i){1'b0}}, full_mnt_a, {i{1'b0}} } & {21{full_mnt_b[i]}};
		end
	endgenerate
	
	logic V_mnt;
	wallace_tree_plus tree(
		.partial_products(partial_products),
		.summ(mantissa_c),
		.V_mnt(V_mnt)
	);
	logic [5:0] exp_check;
	exp_subtractor_6bit exp_normalizer_6_bit(
		.a({1'b0, exp_c}),
		.b({5'b0, V_mnt}),
		.sub_op(1'b0),
		.diff(exp_check),
		.c_out()
	);
	assign V_2 = exp_check[5];
	assign V = V_1 | V_2;
	
	/*--- С К Л Е Й К А О Т В Е Т А ---*/
	assign N = (a[14:0] == 15'd0) || (b[14:0] == 15'd0);
	assign c = ({16{N}} & 16'h0000) | ({16{~N}} & {sign, exp_check[4:0], mantissa_c}); 	// склеиваем ответ
endmodule

module wallace_tree_plus (	// Строго говоря, это дерево Дадды, но название Уоллеса узнаётся лучше
	input logic  [20:0] partial_products [10:0],
	
	output logic [9:0] summ, // 1 подразумевается
	output logic V_mnt
);
	logic [20:0] partial_products_1 [8:0];
	logic [20:0] partial_products_2 [5:0];
	logic [20:0] partial_products_3 [3:0];
	logic [20:0] partial_products_4 [2:0];
	logic [20:0] partial_products_5 [1:0];
	
	/* 
	+---------+
	|  Шаг 1. | Сжать всё до 9. До 9 индекса всё просто переписываем, до 13 вычисялем, а после 13 просто 
	+---------+
	*/
	// сдвигаем вверх на 2 строки, так как выбрал ромбовидную форму, как в учебнике, не треугольную,
	// которую приводит Википедия.
	genvar i;
	genvar j;
	generate
		for (i = 0; i < 21; i++) begin: gen_1		// Проходимся по всем столбцам
			if (i <= 8) begin: gen_1_if					// Когда мы на первых 9 столбцах, то просто переписываем их построчно
				for (j = 0; j < 9; j++) begin: gen_1_1
					assign partial_products_1[j][i] = partial_products[j][i];
				end
			end else	if (i > 13) begin: gen_1_else			// Когда мы на с 14 и до конца, то просто подднимаем вверх на 11 -9 
				for (j = 0; j < 9; j++) begin: gen_1_2
					assign partial_products_1[j][i] = partial_products[j + 2][i];
				end
			end
		end
	endgenerate
														// Когда мы на столбцах с 9 по 13, связываем их через сумматоры				
	// 9 столбец
	ha ha_1_9 (
		.a(partial_products[0][9]),
		.b(partial_products[1][9]),		
		.r(partial_products_1[0][9]),
		.c_out(partial_products_1[8][10])
	);
	assign partial_products_1[1][9] = partial_products[2][9];
	assign partial_products_1[2][9] = partial_products[3][9];
	assign partial_products_1[3][9] = partial_products[4][9];
	assign partial_products_1[4][9] = partial_products[5][9];
	assign partial_products_1[5][9] = partial_products[6][9];
	assign partial_products_1[6][9] = partial_products[7][9];
	assign partial_products_1[7][9] = partial_products[8][9];
	assign partial_products_1[8][9] = partial_products[9][9];
				
	// 10 столбец
	fa fa_1_10 (
		.a(partial_products[0][10]),
		.b(partial_products[1][10]),
		.c_in(partial_products[2][10]),
		.r(partial_products_1[0][10]),
		.c_out(partial_products_1[7][11])
	);
	ha ha_1_10 (
		.a(partial_products[3][10]),
		.b(partial_products[4][10]),		
		.r(partial_products_1[1][10]),
		.c_out(partial_products_1[8][11])
	);
	assign partial_products_1[2][10] = partial_products[5][10];
	assign partial_products_1[3][10] = partial_products[6][10];
	assign partial_products_1[4][10] = partial_products[7][10];
	assign partial_products_1[5][10] = partial_products[8][10];
	assign partial_products_1[6][10] = partial_products[9][10];
	assign partial_products_1[7][10] = partial_products[10][10];
				
	// 11 столбец
	fa fa_1_11 (
		.a(partial_products[1][11]),
		.b(partial_products[2][11]),
		.c_in(partial_products[3][11]),
		.r(partial_products_1[0][11]),
		.c_out(partial_products_1[7][12])
	);
	ha ha_1_11 (
		.a(partial_products[4][11]),
		.b(partial_products[5][11]),		
		.r(partial_products_1[1][11]),
		.c_out(partial_products_1[8][12])
	);
	assign partial_products_1[2][11] = partial_products[6][11];
	assign partial_products_1[3][11] = partial_products[7][11];
	assign partial_products_1[4][11] = partial_products[8][11];
	assign partial_products_1[5][11] = partial_products[9][11];
	assign partial_products_1[6][11] = partial_products[10][11];
				
	// 12 столбец
	fa fa_1_12 (
		.a(partial_products[2][12]),
		.b(partial_products[3][12]),
		.c_in(partial_products[4][12]),
		.r(partial_products_1[0][12]),
		.c_out(partial_products_1[8][13])
	);
	assign partial_products_1[1][12] = partial_products[5][12];
	assign partial_products_1[2][12] = partial_products[6][12];
	assign partial_products_1[3][12] = partial_products[7][12];
	assign partial_products_1[4][12] = partial_products[8][12];
	assign partial_products_1[5][12] = partial_products[9][12];
	assign partial_products_1[6][12] = partial_products[10][12];
	
	// 13 столбец (здесь всё, кроме последнего просто сдвигается)
	assign partial_products_1[0][13] = partial_products[3][13];
	assign partial_products_1[1][13] = partial_products[4][13];
	assign partial_products_1[2][13] = partial_products[5][13];
	assign partial_products_1[3][13] = partial_products[6][13];
	assign partial_products_1[4][13] = partial_products[7][13];
	assign partial_products_1[5][13] = partial_products[8][13];
	assign partial_products_1[6][13] = partial_products[9][13];
	assign partial_products_1[7][13] = partial_products[10][13];
	
	/*
	+---------+
	|  Шаг 2. | Сжать всё до 6.
	+---------+
	*/
	generate
		for (i = 0; i < 21; i++) begin: gen_2		// Проходимся по всем столбцам
			if (i <= 5) begin: Gen_2_if					// Когда мы на первых 6 столбцах, то просто переписываем их построчно
				for (j = 0; j < 6; j++) begin: gen_2_1
					assign partial_products_2[j][i] = partial_products_1[j][i];
				end
			end else	if (i > 16) begin: gen_2_else			// Когда мы на с 17 и до конца, то просто подднимаем вверх на 9 - 6 
				for (j = 0; j < 6; j++) begin: gen_2_2
					assign partial_products_2[j][i] = partial_products_1[j + 3][i];
				end
			end
		end
	endgenerate
														// Когда мы на столбцах с 6 по 16, связываем их через сумматоры				
	// 6 столбец
	ha ha_2_6(
		.a(partial_products_1[0][6]),
		.b(partial_products_1[1][6]),		
		.r(partial_products_2[0][6]),
		.c_out(partial_products_2[5][7])
	);
	generate
		for (i = 1; i < 6; i++) begin: gen_2_misk
			assign partial_products_2[i][6] = partial_products_1[i + 1][6];
		end
	endgenerate
	
	// 7 столбец
	fa fa_2_7 (
		.a(partial_products_1[0][7]),
		.b(partial_products_1[1][7]),
		.c_in(partial_products_1[2][7]),
		.r(partial_products_2[0][7]),
		.c_out(partial_products_2[4][8])
	);
	ha ha_2_7(
		.a(partial_products_1[3][7]),
		.b(partial_products_1[4][7]),		
		.r(partial_products_2[1][7]),
		.c_out(partial_products_2[5][8])
	);
	assign partial_products_2[2][7] = partial_products_1[5][7];
	assign partial_products_2[3][7] = partial_products_1[6][7];
	assign partial_products_2[4][7] = partial_products_1[7][7];
	
	// 8 столбец
	fa fa_2_8_1 (
		.a(partial_products_1[0][8]),
		.b(partial_products_1[1][8]),
		.c_in(partial_products_1[2][8]),
		.r(partial_products_2[0][8]),
		.c_out(partial_products_2[3][9])
	);
	fa fa_2_8_2 (
		.a(partial_products_1[3][8]),
		.b(partial_products_1[4][8]),
		.c_in(partial_products_1[5][8]),
		.r(partial_products_2[1][8]),
		.c_out(partial_products_2[4][9])
	);
	ha ha_2_8(
		.a(partial_products_1[6][8]),
		.b(partial_products_1[7][8]),		
		.r(partial_products_2[2][8]),
		.c_out(partial_products_2[5][9])
	);
	assign partial_products_2[3][8] = partial_products_1[8][8];
	
	// с 9 по 13 столбцы (и заносит три переноса в 14-й)
	generate
		for (i = 9; i < 14; i++) begin: gen_2_end
			fa fa_2_9to13_1 (
				.a(partial_products_1[0][i]),
				.b(partial_products_1[1][i]),
				.c_in(partial_products_1[2][i]),
				.r(partial_products_2[0][i]),
				.c_out(partial_products_2[3][i+1])
			);
			fa fa_2_9to13_2 (
				.a(partial_products_1[3][i]),
				.b(partial_products_1[4][i]),
				.c_in(partial_products_1[5][i]),
				.r(partial_products_2[1][i]),
				.c_out(partial_products_2[4][i+1])
			);
			fa fa_2_9to13_3 (
				.a(partial_products_1[6][i]),
				.b(partial_products_1[7][i]),
				.c_in(partial_products_1[8][i]),
				.r(partial_products_2[2][i]),
				.c_out(partial_products_2[5][i+1])
			);
		end
	endgenerate
	
	// 14 столбец
	fa fa_2_14_1 (
		.a(partial_products_1[2][14]),
		.b(partial_products_1[3][14]),
		.c_in(partial_products_1[4][14]),
		.r(partial_products_2[0][14]),
		.c_out(partial_products_2[4][15])
	);
	fa fa_2_14_2 (
		.a(partial_products_1[5][14]),
		.b(partial_products_1[6][14]),
		.c_in(partial_products_1[7][14]),
		.r(partial_products_2[1][14]),
		.c_out(partial_products_2[5][15])
	);
	assign partial_products_2[2][14] = partial_products_1[8][14];
	
	// 15 столбец
	fa fa_2_15 (
		.a(partial_products_1[3][15]),
		.b(partial_products_1[4][15]),
		.c_in(partial_products_1[5][15]),
		.r(partial_products_2[0][15]),
		.c_out(partial_products_2[5][16])
	);
	assign partial_products_2[1][15] = partial_products_1[6][15];
	assign partial_products_2[2][15] = partial_products_1[7][15];
	assign partial_products_2[3][15] = partial_products_1[8][15];	
	
	// 16 столбец
	assign partial_products_2[0][16] = partial_products_1[4][16];
	assign partial_products_2[1][16] = partial_products_1[5][16];
	assign partial_products_2[2][16] = partial_products_1[6][16];
	assign partial_products_2[3][16] = partial_products_1[7][16];
	assign partial_products_2[4][16] = partial_products_1[8][16];
	
	/*
	+---------+
	|  Шаг 3. | Сжать всё до 4.
	+---------+
	*/
	
	generate
		for (i = 0; i < 21; i++) begin: gen_3		// Проходимся по всем столбцам
			if (i < 4) begin:	gen_3_if				// Когда мы на первых 4 столбцах, то просто переписываем их построчно
				for (j = 0; j < 4; j++) begin: gen_3_1
					assign partial_products_3[j][i] = partial_products_2[j][i];
				end
			end else	if (i > 18) begin: gen_3_else			// Когда мы на с 19 и до конца, то просто подднимаем вверх на 6 - 4 
				for (j = 0; j < 4; j++) begin: gen_3_2
					assign partial_products_3[j][i] = partial_products_2[j + 2][i];
				end
			end
		end
	endgenerate
	
	// 4 столбец
	ha ha_3_4(
		.a(partial_products_2[0][4]),
		.b(partial_products_2[1][4]),		
		.r(partial_products_3[0][4]),
		.c_out(partial_products_3[3][5])
	);
	assign partial_products_3[1][4] = partial_products_2[2][4];
	assign partial_products_3[2][4] = partial_products_2[3][4];
	assign partial_products_3[3][4] = partial_products_2[4][4];		
	
	// 5 столбец
	fa fa_3_5 (
		.a(partial_products_2[0][5]),
		.b(partial_products_2[1][5]),
		.c_in(partial_products_2[2][5]),
		.r(partial_products_3[0][5]),
		.c_out(partial_products_3[2][6])
	);
	ha ha_3_5(
		.a(partial_products_2[3][5]),
		.b(partial_products_2[4][5]),		
		.r(partial_products_3[1][5]),
		.c_out(partial_products_3[3][6])
	);
	assign partial_products_3[2][5] = partial_products_2[5][5];		

	// с 6 по 16 столбцы (и заносит два переноса в 17-й)
	generate
		for (i = 6; i < 17; i++) begin: gen_3_6_16
			fa fa_3_6to16_1 (
				.a(partial_products_2[0][i]),
				.b(partial_products_2[1][i]),
				.c_in(partial_products_2[2][i]),
				.r(partial_products_3[0][i]),
				.c_out(partial_products_3[2][i+1])
			);
			fa fa_3_6to16_2 (
				.a(partial_products_2[3][i]),
				.b(partial_products_2[4][i]),
				.c_in(partial_products_2[5][i]),
				.r(partial_products_3[1][i]),
				.c_out(partial_products_3[3][i+1])
			);
		end
	endgenerate
	
	// 17 столбец
	fa fa_3_17 (
		.a(partial_products_2[2][17]),
		.b(partial_products_2[3][17]),
		.c_in(partial_products_2[4][17]),
		.r(partial_products_3[0][17]),
		.c_out(partial_products_3[3][18])
	);
	assign partial_products_3[1][17] = partial_products_2[5][17];

	// 18 столбец
	assign partial_products_3[0][18] = partial_products_2[3][18];		
	assign partial_products_3[1][18] = partial_products_2[4][18];		
	assign partial_products_3[2][18] = partial_products_2[5][18];			
	
	/*
	+---------+
	|  Шаг 4. | Сжать всё до 3.
	+---------+
	*/
	
	// с 0 по 2 ничего не меняется
	assign partial_products_4[0][0] = partial_products_3[0][0];		
		
	assign partial_products_4[0][1] = partial_products_3[0][1];		
	assign partial_products_4[1][1] = partial_products_3[1][1];		
				
	assign partial_products_4[0][2] = partial_products_3[0][2];		
	assign partial_products_4[1][2] = partial_products_3[1][2];		
	assign partial_products_4[2][2] = partial_products_3[2][2];		
	
	// 3 столбец полусумматор
	ha ha_4_3(
		.a(partial_products_3[0][3]),
		.b(partial_products_3[1][3]),		
		.r(partial_products_4[0][3]),
		.c_out(partial_products_4[2][4])
	);
	assign partial_products_4[1][3] = partial_products_3[2][3];		
	assign partial_products_4[2][3] = partial_products_3[3][3];		
	
	// 4
	fa fa_4_4 (
		.a(partial_products_3[0][4]),
		.b(partial_products_3[1][4]),
		.c_in(partial_products_3[2][4]),
		.r(partial_products_4[0][4]),
		.c_out(partial_products_4[2][5])
	);
	assign partial_products_4[1][4] = partial_products_3[3][4];		
	
	// с 5 по 18 по полному сумматору и с заносом в 19
	generate
		for (i = 5; i < 19; i++) begin: gen_4_5_18
			fa fa_4_5to18 (
				.a(partial_products_3[0][i]),
				.b(partial_products_3[1][i]),
				.c_in(partial_products_3[2][i]),
				.r(partial_products_4[0][i]),
				.c_out(partial_products_4[2][i+1])
			);
			assign partial_products_4[1][i] = partial_products_3[3][i];
		end
	endgenerate
	
	// 19
	assign partial_products_4[0][19] = partial_products_3[2][19];		
	assign partial_products_4[1][19] = partial_products_3[3][19];		
	
	// 20
	assign partial_products_4[2][20] = partial_products_3[3][20];		
	
	/*
	+---------+
	|  Шаг 5. | Сжать всё до 2.
	+---------+
	*/
	
	// 0 и 1 просто переписываем
	assign partial_products_5[0][0] = partial_products_4[0][0];		
	assign partial_products_5[1][0] = 1'b0;
	
	assign partial_products_5[0][1] = partial_products_4[0][1];		
	assign partial_products_5[1][1] = partial_products_4[1][1];		
	
	// 2 получумматор
	ha ha_5_2(
		.a(partial_products_4[0][2]),
		.b(partial_products_4[1][2]),		
		.r(partial_products_5[0][2]),
		.c_out(partial_products_5[1][3])
	);
	assign partial_products_5[1][2] = partial_products_4[2][2];	
	
	// с 3 и до 20 по одному сумматору
	generate
		for (i = 3; i < 20; i++) begin: gen_5_3_20
			fa fa_5_3to20 (
				.a(partial_products_4[0][i]),
				.b(partial_products_4[1][i]),
				.c_in(partial_products_4[2][i]),
				.r(partial_products_5[0][i]),
				.c_out(partial_products_5[1][i+1])
			);
		end
	endgenerate
	
	// в 20 просто сдвинуть вверх
	assign partial_products_5[0][20] = partial_products_4[2][20];	
	
	/*
	+---------+
	|  Шаг 6. | Слажать в конце.
	+---------+
	*/
	// Это очень простой сумматор
	logic [21:0] summ_22;
	particular_summs_adder adderman_22(
		.part_sum_1({1'b0, partial_products_5[0]}),
		.part_sum_2({1'b0, partial_products_5[1]}),
		.summanissa(summ_22)
	);
	/* Когда у нас случилось, что 22 бит 1, значит число не нормализовано. Надо просто сдвинуть его
	вправо (заодно уже и отрежу младшие биты) и выдать флаг переполнения мантиссы, чтобы снаружи
	кто-нибудь привавил 1 к экспоненте.*/
	assign summ = ({10{summ_22[21]}} & summ_22[21:12]) | ({10{~summ_22[21]}} & summ_22[20:11]);
	assign V_mnt = summ_22[21];
endmodule

module fa (
	input logic a,
	input logic b,
	input logic c_in,
	
	output logic r,
	output logic c_out
);
	assign r = (~a & ~b & c_in) | (~a & b & ~c_in) | (a & ~b & ~c_in) | (a & b & c_in);
	assign c_out = (c_in & b) | (a & b) | (c_in & a); 	
endmodule

module ha (
	input logic a,
	input logic b,
	
	output logic r,
	output logic c_out
);
	assign r = a ^ b;
	assign c_out = a & b; 	
endmodule

/*--- С Л О Ж И Т Е Л Ь  21  Б И Т Н Ы Х  Ч И С Е Л ---*/
module particular_summs_adder (
	input logic [20:0] part_sum_1,
	input logic [20:0] part_sum_2,
	
	output logic [21:0] summanissa
);
	// расширения входных частичных сумм под удобную битность
	logic [23:0] a_ext;
	logic [23:0] b_ext; 
	assign a_ext = {3'b0, part_sum_1};
	assign b_ext = {3'b0, part_sum_2};
	// 74182 для подсчёта переходных битов с 0 по 15 (я бы два таких сделал, если бы ыбл смысл)
	logic [3:0] gp1, gg1, ctb1;
	logic [3:0] gp2, gg2, ctb2;
	logic c_out_mid;
	// Первый 74182 для младших 16 бит
	lookahead_adders_conductor clg1 (
		.g_P(gp1),
		.g_G(gg1),
		.c_in(1'b0),
		.c_out(ctb1),
		.gg_P(),
		.gg_G()
	);
	// Второй 74182 для старших 8 бит
	lookahead_adders_conductor clg2 (
		.g_P(gp2),
		.g_G(gg2),
		.c_in(ctb1[3]),
		.c_out(ctb2),
		.gg_P(),
		.gg_G()
	);
	
	// Младшие 16 бит
	lookahead_4_adder bits_0_3 (
		.a(a_ext[3:0]),
		.b(b_ext[3:0]),
		.c_in(1'b0),
		.a_out(summanissa[3:0]),
		.g_P(gp1[0]),
		.g_G(gg1[0]),
		.c_out()
	);
	lookahead_4_adder bits_4_7 (
		.a(a_ext[7:4]),
		.b(b_ext[7:4]),
		.c_in(ctb1[0]),
		.a_out(summanissa[7:4]),
		.g_P(gp1[1]),
		.g_G(gg1[1]),
		.c_out()
	);
	lookahead_4_adder bits_8_11 (
		.a(a_ext[11:8]),
		.b(b_ext[11:8]),
		.c_in(ctb1[1]),
		.a_out(summanissa[11:8]),
		.g_P(gp1[2]),
		.g_G(gg1[2]),
		.c_out()
	);
	lookahead_4_adder bits_12_15 (
		.a(a_ext[15:12]),
		.b(b_ext[15:12]),
		.c_in(ctb1[2]),
		.a_out(summanissa[15:12]),
		.g_P(gp1[3]),
		.g_G(gg1[3]),
		.c_out()
	);
	
	// Старшие 8 бит
	lookahead_4_adder bits_16_19(
		.a(a_ext[19:16]),
		.b(b_ext[19:16]),
		.c_in(ctb2[0]),
		.a_out(summanissa[19:16]), 
		.g_P(gp2[0]),
		.g_G(gg2[0]),
		.c_out()
	);	
	lookahead_4_adder bits_20_23(
		.a(a_ext[23:20]),
		.b(b_ext[23:20]),
		.c_in(ctb2[1]),
		.a_out({2'b0, summanissa[21:20]}),
		.g_P(gp2[1]),
		.g_G(gg2[1]),
		.c_out()
	);
endmodule

/* шестибитный сложитель (вычитатель), используемый для расширенных экспонент */
module exp_subtractor_6bit (
	input logic [5:0] a,
	input logic [5:0] b,
	input logic sub_op, // просто флаг вычитания
	
	output [5:0] diff,
	output c_out
);

	logic [5:0] b_inv;
	
	logic c_in;
	logic [3:0] sum_low;
	
	logic c_low;
	logic sum_mid;
	
	logic c_mid;
	logic sum_high;

   b_subtractor_prep #(.bits(6)) prep (
        .b(b),
        .sub_op(sub_op),
        .b_out(b_inv),
        .c_in(c_in)
    );
	
	lookahead_4_adder adder_low (
        .a(a[3:0]),
        .b(b_inv[3:0]),
        .c_in(c_in),
        .a_out(sum_low),
		  .g_P(),
			.g_G(),
        .c_out(c_low)
   );
	
	// сложим верхние два бита
	
	// 5
	assign sum_mid = a[4] ^ b_inv[4] ^ c_low;
   assign c_mid    = (a[4] & b_inv[4]) | (c_low & (a[4] ^ b_inv[4]));
	
	// 6
   assign sum_high = a[5] ^ b_inv[5] ^ c_mid;
   assign c_out    = (a[5] & b_inv[5]) | (c_mid & (a[5] ^ b_inv[5]));
	
   assign diff   = {sum_high, sum_mid, sum_low};

endmodule
